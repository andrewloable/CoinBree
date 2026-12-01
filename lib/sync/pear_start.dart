import 'package:flutter_pear/flutter_pear.dart';
import 'package:path_provider/path_provider.dart';

import '../security/backup_exclusion.dart';
import 'p2p_port.dart';
import 'pear_p2p_port.dart';

/// Starts the real P2P runtime. The only place in lib/ that calls Pear.start.
/// On iOS flutter_pear's own folder is not excluded from backup by default
/// (docs/phase0-results.md, iOS backup of P2P storage): it is flagged here,
/// and a failure stops sync from starting.
Future<P2pPort> startPear() async {
  final pear = await Pear.start();
  final support = await getApplicationSupportDirectory();
  await excludeFromBackup('${support.path}/flutter_pear');
  return PearP2pPort(pear);
}
