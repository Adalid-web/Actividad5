/// Release-planning policy, not runtime proof of hardware or authorization.
/// Only validation infrastructure may construct evidence. UI must not use
/// this class as an identity or permission source.
enum AgroTarget { android, windows, ios, macos, linux, web, tv }
enum CapabilityMode { blocked, syntheticQa, localReadWrite, onlineOnly, onlineReadOnly }
final class PlatformEvidence {
  final bool encryptedStorage, keyProtection, sessionLifecycle, backupRoundtrip,
      accessibility, remoteIdentity, remoteAuthorization, tvNavigation, releaseVerified;
  const PlatformEvidence({this.encryptedStorage=false,this.keyProtection=false,
    this.sessionLifecycle=false,this.backupRoundtrip=false,this.accessibility=false,
    this.remoteIdentity=false,this.remoteAuthorization=false,this.tvNavigation=false,
    this.releaseVerified=false});
}
CapabilityMode plannedMode(AgroTarget target,PlatformEvidence proof,{bool syntheticQa=false}) {
  // Synthetic QA is never production authorization.
  if(syntheticQa) return CapabilityMode.syntheticQa;
  if(!proof.releaseVerified || !proof.sessionLifecycle || !proof.accessibility) return CapabilityMode.blocked;
  final online=proof.remoteIdentity&&proof.remoteAuthorization;
  if(target==AgroTarget.web) return online?CapabilityMode.onlineOnly:CapabilityMode.blocked;
  if(target==AgroTarget.tv) return online&&proof.tvNavigation?CapabilityMode.onlineReadOnly:CapabilityMode.blocked;
  return proof.encryptedStorage&&proof.keyProtection&&proof.backupRoundtrip
    ?CapabilityMode.localReadWrite:CapabilityMode.blocked;
}
