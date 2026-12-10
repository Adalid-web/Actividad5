import 'package:flutter/foundation.dart' show kDebugMode;

// Source-controlled gate. The verified QA builder alone changes this constant
// in an isolated copy with a different application ID. No preference, remotely
// supplied setting or --dart-define can activate this path in the base build.
const bool agricultureCandidateSource = true;
const bool agricultureEnabled = agricultureCandidateSource && kDebugMode;
const bool credentialCandidateSource = true;
const bool credentialEnabled =
    agricultureEnabled && credentialCandidateSource && kDebugMode;
const bool servicesCandidateSource = false;
const bool servicesEnabled =
    credentialEnabled && servicesCandidateSource && kDebugMode;
const bool insightsCandidateSource = false;
const bool insightsEnabled =
    servicesEnabled && insightsCandidateSource && kDebugMode;
const bool conversationsCandidateSource = false;
const bool conversationsEnabled =
    insightsEnabled && conversationsCandidateSource && kDebugMode;
const bool libraryCandidateSource = false;
const bool libraryEnabled =
    conversationsEnabled && libraryCandidateSource && kDebugMode;
const bool modelRegistryCandidateSource = false;
const bool modelRegistryEnabled =
    libraryEnabled && modelRegistryCandidateSource && kDebugMode;
const int identitySchemaVersion = modelRegistryEnabled
    ? 14
    : libraryEnabled
    ? 11
    : conversationsEnabled
    ? 10
    : insightsEnabled
    ? 9
    : (servicesEnabled
          ? 8
          : (credentialEnabled ? 7 : (agricultureEnabled ? 6 : 5)));

// Separate source gate for an explicitly isolated sync QA stage.
const bool farmSyncCandidateSource = false;
const bool farmSyncEnabled =
    agricultureEnabled &&
    credentialEnabled &&
    farmSyncCandidateSource &&
    kDebugMode;

// Explicit legacy enrollment candidate. No automatic enrollment from login.
const bool legacyMigrationCandidateSource = false;
const bool legacyMigrationEnabled =
    credentialEnabled && legacyMigrationCandidateSource && kDebugMode;

// The local assistant uses the existing authenticated read model only.
const bool assistantCandidateSource = true;
const bool assistantEnabled =
    agricultureEnabled && assistantCandidateSource && kDebugMode;

// Offline model is optional, reviewed and embedded only in an isolated QA build.
const bool nativeVisionCandidateSource = false;
const bool nativeVisionEnabled =
    insightsEnabled && nativeVisionCandidateSource && kDebugMode;

// Unverified, owner-only inventory synchronization; explicitly separate QA build.
const bool inventoryClientCandidateSource = false;
const bool inventoryClientEnabled =
    libraryEnabled &&
    farmSyncEnabled &&
    inventoryClientCandidateSource &&
    kDebugMode;

// Desktop worker activated only by reviewed host-specific QA packaging.
const bool desktopWorkerCandidateSource = false;
const String desktopWorkerManifestSha256 = '';
const bool desktopWorkerEnabled =
    libraryEnabled && desktopWorkerCandidateSource && kDebugMode;

// Candidate local identity outside Android. Not enabled by existing QA stages:
// native secure storage/locking, credential journal and cipher must first pass
// their target-platform validation. Never override from preference or network.
const bool nativeIdentityCandidateSource = false;
const bool nativeIdentityEnabled =
    modelRegistryEnabled && nativeIdentityCandidateSource && kDebugMode;
