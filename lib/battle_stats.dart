/// Statistics and medals of Battle Team, computed from the battle logs
/// (decision 143): per unit, section and player, for a battle, a war and
/// the game; medals at the thresholds of `medals.yaml`; hit rates far above
/// the norm. And the battle log as players read it, in rows: whole, or one
/// section's, cut to what it learned (decisions 234, 237), and as plain
/// lines (`LogLine`) for files and readers.
///
/// Pure Dart with no I/O: the caller passes the log entries and the
/// `medals.yaml` data.
library;

export 'src/battle_log.dart';
export 'src/battle_tally.dart';
export 'src/hit_rate_flags.dart';
export 'src/log_line.dart';
export 'src/log_roster.dart';
export 'src/medals.dart';
export 'src/sections_learned.dart';
export 'src/stats.dart';
