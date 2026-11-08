import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:social_login_backend/social_login_backend.dart';

Future<void> main() async {
  final config = BackendConfig.fromEnvironment();
  configureLogging(level: config.logLevel, format: config.logFormat);
  final log = Log('startup');

  final auditFile = config.auditLogFile;
  final audit = auditFile == null ? AuditLog() : AuditLog.toFile(auditFile);

  log.info('starting social login backend', {
    'version': backendVersion,
    'dart': Platform.version.split(' ').first,
    'config': config.describe(),
  });

  final handler = buildHandler(config: config, audit: audit);
  final server = await shelf_io.serve(handler, config.host, config.port);
  server.autoCompress = true;
  log.info('listening', {
    'address': server.address.address,
    'port': server.port,
  });

  Future<void> shutdown(ProcessSignal signal) async {
    log.info('shutting down', {'signal': signal.toString()});
    await server.close();
    await audit.close();
    exit(0);
  }

  // Optional PID file, e.g. for newsyslog on macOS.
  final pidFile = Platform.environment['PID_FILE'];
  if (pidFile != null && pidFile.isNotEmpty) {
    File(pidFile).writeAsStringSync('$pid\n');
  }

  ProcessSignal.sigint.watch().listen(shutdown);
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen(shutdown);
    // Log rotation: re-open the audit log file.
    ProcessSignal.sighup.watch().listen((_) => audit.reopen());
  }
}
