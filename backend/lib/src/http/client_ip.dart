import 'dart:io';

import 'package:shelf/shelf.dart';

/// Determines the client IP address.
///
/// `X-Forwarded-For` can be set by anyone, so it is only honoured when the
/// direct peer is a configured trusted proxy. The header is then walked from
/// the right, skipping further trusted proxies; the first untrusted hop is
/// the client.
String resolveClientIp(Request request, Set<String> trustedProxies) {
  final info = request.context['shelf.io.connection_info'];
  var ip = info is HttpConnectionInfo ? info.remoteAddress.address : 'unknown';
  if (!trustedProxies.contains(ip)) return ip;

  final forwarded = request.headers['x-forwarded-for'];
  if (forwarded == null) return ip;
  final hops = forwarded
      .split(',')
      .map((h) => h.trim())
      .where((h) => h.isNotEmpty)
      .toList();
  for (var i = hops.length - 1; i >= 0; i--) {
    final hop = hops[i];
    if (InternetAddress.tryParse(hop) == null) break; // garbage: stop here
    ip = hop;
    if (!trustedProxies.contains(hop)) break;
  }
  return ip;
}
