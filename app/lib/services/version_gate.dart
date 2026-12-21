import '../models/models.dart';

class Semver {
  const Semver(this.major, this.minor, this.patch);
  final int major;
  final int minor;
  final int patch;

  static Semver? tryParse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    final parts = cleaned.split('.');
    if (parts.length != 3) return null;
    final major = int.tryParse(parts[0]);
    final minor = int.tryParse(parts[1]);
    final patch = int.tryParse(parts[2]);
    if (major == null || minor == null || patch == null) return null;
    return Semver(major, minor, patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

/// Client-side mirror of the Worker's Sheet-driven version check:
/// - Major or minor outdated -> updateRequired (blocks app until updated)
/// - Patch outdated -> updateAvailable (non-blocking banner)
VersionCheckResult evaluateLocalVersionGate({
  required String currentVersion,
  required String latestVersion,
  required String downloadUrl,
}) {
  final current = Semver.tryParse(currentVersion);
  final latest = Semver.tryParse(latestVersion);
  if (current == null || latest == null) {
    return VersionCheckResult(
      status: VersionGateStatus.upToDate,
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      downloadUrl: downloadUrl,
      message: 'Version check skipped.',
    );
  }

  if (current.major < latest.major ||
      (current.major == latest.major && current.minor < latest.minor)) {
    return VersionCheckResult(
      status: VersionGateStatus.updateRequired,
      currentVersion: '$current',
      latestVersion: '$latest',
      downloadUrl: downloadUrl,
      message: 'Version $latest is required to stay compatible with the spreadsheet.',
    );
  }

  if (current.major == latest.major &&
      current.minor == latest.minor &&
      current.patch < latest.patch) {
    return VersionCheckResult(
      status: VersionGateStatus.updateAvailable,
      currentVersion: '$current',
      latestVersion: '$latest',
      downloadUrl: downloadUrl,
      message: 'Update $latest is available.',
    );
  }

  return VersionCheckResult(
    status: VersionGateStatus.upToDate,
    currentVersion: '$current',
    latestVersion: '$latest',
    downloadUrl: downloadUrl,
    message: 'App is up to date.',
  );
}
