import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  static const String defaultServerListUrl =
      'https://www.nkbe.top/bilisponsorblock/servers.v4.json';
  static final Dio _probeDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
      sendTimeout: const Duration(seconds: 4),
    ),
  );

  static String get _blockServer => Pref.blockServer;

  static final _options = Options(
    followRedirects: true,
    extra: const {'account': NoAccount()},
    // https://github.com/hanydd/BilibiliSponsorBlock/wiki/API#1-%E5%85%AC%E7%94%A8%E5%8F%82%E6%95%B0
    headers: kDebugMode
        ? null
        : {
            'origin': Constants.appName,
            'x-ext-version': BuildConfig.versionName,
          },
    validateStatus: (status) => true,
  );

  static Error _getErrMsg(Response res) {
    String statusMessage = switch (res.statusCode) {
      200 => '意料之外的响应',
      400 => '参数错误',
      403 => '被自动审核机制拒绝',
      404 => '未找到数据',
      409 => '重复提交',
      429 => '提交太快（触发速率控制）',
      500 => '服务器无法获取信息',
      -1 => res.data['message'].toString(), // DioException
      _ => res.statusMessage ?? res.statusCode.toString(),
    };
    if (res.statusCode != null && res.statusCode != -1) {
      final data = res.data;
      if (res.statusCode == 200 ||
          (data is String && data.isNotEmpty && data.length < 200)) {
        statusMessage = '$statusMessage：$data';
      }
    }
    return Error(statusMessage, code: res.statusCode);
  }

  static String _api(String url) {
    if (_blockServer.isEmpty) throw StateError('请先选择空降助手服务器节点');
    return '$_blockServer/api/$url';
  }

  static Future<List<Map<String, dynamic>>> fetchServers(String listUrl) async {
    final uri = Uri.tryParse(listUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('请先填写有效的节点清单 JSON 地址');
    }
    final response = await _probeDio.get<String>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.plain,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        validateStatus: (_) => true,
      ),
    );
    if (response.statusCode != 200 || response.data == null) {
      throw FormatException('请求节点清单失败（HTTP ${response.statusCode ?? '未知'}）');
    }
    final decoded = jsonDecode(response.data!);
    if (decoded is! Map) throw const FormatException('节点清单 JSON 顶层必须为对象');
    final servers = decoded['servers'];
    if (servers is! List) throw const FormatException('节点清单缺少 servers');
    final result = <Map<String, dynamic>>[];
    for (final item in servers) {
      if (item is! Map || item['url'] is! String) {
        throw const FormatException('节点信息格式无效');
      }
      final serverUri = Uri.tryParse((item['url'] as String).trim());
      if (serverUri == null ||
          !serverUri.hasScheme ||
          serverUri.host.isEmpty ||
          !{'http', 'https'}.contains(serverUri.scheme)) {
        throw const FormatException('节点地址格式无效');
      }
      result.add(Map<String, dynamic>.from(item));
    }
    return result;
  }

  static Future<SponsorBlockProbeResult> probeServer(
    String server, {
    Duration? timeout,
  }) async {
    if (server.trim().isEmpty) {
      return const SponsorBlockProbeResult(
        readyError: '连接失败',
        segmentsError: '连接失败',
      );
    }
    final baseUrl = server.replaceFirst(RegExp(r'/+$'), '');
    final results = await Future.wait([
      _probeEndpoint(
        '$baseUrl/api/ready',
        isSegments: false,
        timeout: timeout,
      ),
      _probeEndpoint(
        '$baseUrl/api/skipSegments/0000',
        isSegments: true,
        timeout: timeout,
      ),
    ]);
    return SponsorBlockProbeResult(
      readyLatencyMs: results[0].latencyMs,
      readyError: results[0].error,
      segmentsLatencyMs: results[1].latencyMs,
      segmentsError: results[1].error,
    );
  }

  static Future<bool> checkServerReady(String server) async {
    if (server.trim().isEmpty) return false;
    final result = await _probeEndpoint(
      '${server.replaceFirst(RegExp(r'/+$'), '')}/api/ready',
      isSegments: false,
      timeout: Duration(seconds: Pref.blockServerProbeTimeout),
    );
    return result.error == null;
  }

  static Future<({int? latencyMs, String? error})> _probeEndpoint(
    String url, {
    required bool isSegments,
    Duration? timeout,
  }) async {
    final stopwatch = Stopwatch()..start();
    final requestTimeout = timeout ?? const Duration(seconds: 4);
    try {
      final response = await _probeDio
          .get<String>(
            url,
            options: Options(
              responseType: ResponseType.plain,
              connectTimeout: requestTimeout,
              receiveTimeout: requestTimeout,
              validateStatus: (_) => true,
            ),
          )
          .timeout(requestTimeout);
      stopwatch.stop();
      if (response.statusCode != 200 || response.data == null) {
        return (latencyMs: stopwatch.elapsedMilliseconds, error: '连接失败');
      }
      if (!isSegments) {
        return response.data!.trim() == 'OK'
            ? (latencyMs: stopwatch.elapsedMilliseconds, error: null)
            : (latencyMs: stopwatch.elapsedMilliseconds, error: '响应异常');
      }
      final data = jsonDecode(response.data!);
      if (data is! List ||
          !data.every(
            (item) =>
                item is Map &&
                item['videoID'] is String &&
                item['segments'] is List,
          )) {
        return (latencyMs: stopwatch.elapsedMilliseconds, error: '响应格式异常');
      }
      return (latencyMs: stopwatch.elapsedMilliseconds, error: null);
    } on DioException catch (e) {
      stopwatch.stop();
      return (
        latencyMs: stopwatch.elapsedMilliseconds,
        error: e.type == DioExceptionType.connectionTimeout ||
                e.type == DioExceptionType.receiveTimeout
            ? '超时'
            : '连接失败',
      );
    } on TimeoutException {
      stopwatch.stop();
      return (latencyMs: stopwatch.elapsedMilliseconds, error: '超时');
    } on FormatException {
      stopwatch.stop();
      return (latencyMs: stopwatch.elapsedMilliseconds, error: '响应格式异常');
    } catch (_) {
      stopwatch.stop();
      return (latencyMs: stopwatch.elapsedMilliseconds, error: '连接失败');
    }
  }
  static Future<Response> _get(
    String api, {
    Map<String, dynamic>? queryParameters,
  }) => Request().get(
    _api(api),
    queryParameters: queryParameters,
    options: _options,
  );

  static Future<Response> _post(
    String api, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) => Request().post(
    _api(api),
    data: data,
    queryParameters: queryParameters,
    options: _options,
  );

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
  }) async {
    if (_blockServer.isEmpty) {
      return const Error('请先选择空降助手服务器节点');
    }
    final res = await _get(
      SponsorBlockApi.skipSegments,
      queryParameters: {'videoID': bvid, 'cid': cid},
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
      }
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) async {
    assert((type == null) != (category == null));
    final res = await _post(
      SponsorBlockApi.voteOnSponsorTime,
      queryParameters: {
        'UUID': uuid,
        'type': ?type,
        'category': ?category?.name,
        'userID': Pref.blockUserID,
      },
    );
    return res.statusCode == 200 ? const Success(null) : _getErrMsg(res);
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) async {
    final res = await _post(
      SponsorBlockApi.viewedVideoSponsorTime,
      data: {'UUID': uuid},
    );
    return res.statusCode == 200 ? const Success(null) : _getErrMsg(res);
  }

  static Future<LoadingState<void>> ready() async {
    if (_blockServer.isEmpty) return const Error('尚未选择服务器节点');
    final res = await _get(SponsorBlockApi.ready);
    if (res.statusCode == 200) {
      return const Success(null);
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) async {
    if (_blockServer.isEmpty) return const Error('尚未选择服务器节点');
    final res = await _get(
      SponsorBlockApi.userInfo,
      queryParameters: {
        'userID': userId ?? Pref.blockUserID,
        'values': jsonEncode(query),
      },
    );
    if (res.statusCode == 200) {
      return Success(UserInfo.fromJson(res.data));
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) async {
    final res = await _post(
      SponsorBlockApi.skipSegments,
      data: {
        'videoID': bvid,
        'cid': cid.toString(),
        'userID': Pref.blockUserID,
        'userAgent': kDebugMode
            ? Constants.userAgent
            : '${Constants.appName}/${BuildConfig.versionName}',
        'videoDuration': videoDuration,
        'segments': segments
            .map(
              (item) => {
                'segment': [item.segment.first, item.segment.second],
                'category': item.category.name,
                'actionType': item.actionType.name,
              },
            )
            .toList(),
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
      }
    }
    return _getErrMsg(res);
  }

  /// {
  ///   "bvID": string,     // B站视频BVID
  ///   "cid": string,      // 视频CID
  ///   "ytbID": string,    // YouTube视频ID
  ///   "UUID": string,     // 绑定记录的UUID（不是视频中片段的UUID，是绑定记录本身的UUID）
  ///   "votes": int,       // 绑定记录的投票数
  ///   "locked": int,      // 绑定记录是否锁定
  /// }
  /// TODO: show port video info dialog
  static Future<LoadingState<String>> getPortVideo({
    required String bvid,
    required int cid,
  }) async {
    final res = await _get(
      SponsorBlockApi.portVideo,
      queryParameters: {
        'videoID': bvid,
        'cid': cid.toString(),
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['ytbID'] case String ytbId) {
          return Success(ytbId);
        }
      }
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) async {
    final res = await _post(
      SponsorBlockApi.portVideo,
      data: {
        'bvID': bvid,
        'cid': cid.toString(),
        'ytbID': ytbId,
        'userID': Pref.blockUserID,
        'biliDuration': videoDuration,
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['UUID'] case String uuid) {
          return Success(uuid);
        }
      }
    }
    return _getErrMsg(res);
  }
}

class SponsorBlockProbeResult {
  const SponsorBlockProbeResult({
    this.readyLatencyMs,
    this.readyError,
    this.segmentsLatencyMs,
    this.segmentsError,
  });

  final int? readyLatencyMs;
  final String? readyError;
  final int? segmentsLatencyMs;
  final String? segmentsError;

  bool get isAvailable =>
      readyError == null && segmentsError == null;
}
