package com.agrosmart.agrosmart_preview;

import android.annotation.TargetApi;
import android.app.KeyguardManager;
import android.content.Context;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.Build;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyInfo;
import android.security.keystore.KeyProperties;

import java.security.KeyFactory;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.SignatureException;
import java.security.InvalidKeyException;
import java.security.spec.ECGenParameterSpec;
import java.util.Arrays;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

/** Isolated native preparation. No prompt, enrollment, production aliases,
 * persisted account bindings, or authentication grants in this candidate. */
final class AndroidBiometricKeyBackend {
    private AndroidBiometricKeyBackend() {}

    static String probe(Context context) throws Exception {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return "unsupported_api";
        }
        return Api31.probe(context);
    }

    @TargetApi(31)
    private static final class Api31 {
        static synchronized String probe(Context context) throws Exception {
            KeyguardManager keyguard = context.getSystemService(KeyguardManager.class);
            BiometricManager manager = context.getSystemService(BiometricManager.class);
            if (keyguard == null || !keyguard.isDeviceSecure()) {
                return "no_secure_lock";
            }
            if (manager == null || manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    != BiometricManager.BIOMETRIC_SUCCESS) {
                return "strong_biometric_unavailable";
            }
            KeyStore store = KeyStore.getInstance("AndroidKeyStore");
            store.load(null);
            // Test-only unique namespace. Never enumerate, replace or delete user keys.
            String alias = "agrosmart.biometric.qa.v1." + UUID.randomUUID().toString().replace("-", "");
            if (store.containsAlias(alias)) {
                throw new IllegalStateException("QA alias collision");
            }
            try {
                KeyPairGenerator generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore");
                generator.initialize(new KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                        .setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1"))
                        .setDigests(KeyProperties.DIGEST_SHA256)
                        .setUserAuthenticationRequired(true)
                        .setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
                        .setInvalidatedByBiometricEnrollment(true)
                        .build());
                generator.generateKeyPair();
                PrivateKey key = (PrivateKey) store.getKey(alias, null);
                if (key == null) {
                    return "key_policy_rejected:missing_private_key";
                }
                if (key.getEncoded() != null) {
                    return "key_policy_rejected:exportable_private_key";
                }
                KeyInfo info = KeyFactory.getInstance(key.getAlgorithm(), "AndroidKeyStore")
                        .getKeySpec(key, KeyInfo.class);
                // Preserve the existing authorization predicate. Explain rejection
                // using fixed labels only; never expose the key, alias or device IDs.
                if (!hardwarePolicy(info)) {
                    return "key_policy_rejected:" + policyFailures(info);
                }
                // Do not display BiometricPrompt. A signing attempt without authorizing
                // this exact CryptoObject must never produce a signature.
                try {
                    Signature signer = prepare(key).getSignature();
                    if (signer == null) {
                        throw new IllegalStateException("Missing signature operation");
                    }
                    signer.update(new byte[]{1, 2, 3});
                    signer.sign();
                    return "unauthenticated_signing_succeeded";
                } catch (InvalidKeyException | SignatureException rejected) {
                    // Negative outcome only; not a positive hardware or biometric proof.
                    return "unauthenticated_signing_denied";
                }
            } finally {
                // Remove only the synthetic alias created by this probe. Cleanup failure fails QA.
                if (store.containsAlias(alias)) {
                    store.deleteEntry(alias);
                }
                if (store.containsAlias(alias)) {
                    throw new IllegalStateException("QA key cleanup failed");
                }
            }
        }

        private static boolean hardwarePolicy(KeyInfo info) {
            int level = info.getSecurityLevel();
            return (level == KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT
                    || level == KeyProperties.SECURITY_LEVEL_STRONGBOX)
                    && info.getOrigin() == KeyProperties.ORIGIN_GENERATED
                    && info.getKeySize() == 256
                    && info.getPurposes() == KeyProperties.PURPOSE_SIGN
                    && Arrays.asList(info.getDigests()).contains(KeyProperties.DIGEST_SHA256)
                    && info.isUserAuthenticationRequired()
                    && info.isUserAuthenticationRequirementEnforcedBySecureHardware()
                    && info.getUserAuthenticationType() == KeyProperties.AUTH_BIOMETRIC_STRONG
                    && info.getUserAuthenticationValidityDurationSeconds() == -1
                    && info.isInvalidatedByBiometricEnrollment();
        }

        private static String policyFailures(KeyInfo info) {
            List<String> failures = new ArrayList<>();
            int level = info.getSecurityLevel();
            if (level != KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT
                    && level != KeyProperties.SECURITY_LEVEL_STRONGBOX) {
                failures.add("secure_hardware_level");
            }
            if (info.getOrigin() != KeyProperties.ORIGIN_GENERATED) {
                failures.add("key_origin");
            }
            if (info.getKeySize() != 256) {
                failures.add("key_size");
            }
            if (info.getPurposes() != KeyProperties.PURPOSE_SIGN) {
                failures.add("key_purpose");
            }
            if (!Arrays.asList(info.getDigests()).contains(KeyProperties.DIGEST_SHA256)) {
                failures.add("digest_policy");
            }
            if (!info.isUserAuthenticationRequired()) {
                failures.add("authentication_required");
            }
            if (!info.isUserAuthenticationRequirementEnforcedBySecureHardware()) {
                failures.add("hardware_authentication_enforcement");
            }
            if (info.getUserAuthenticationType() != KeyProperties.AUTH_BIOMETRIC_STRONG) {
                failures.add("strong_biometric_only");
            }
            if (info.getUserAuthenticationValidityDurationSeconds() != -1) {
                failures.add("authentication_per_use");
            }
            if (!info.isInvalidatedByBiometricEnrollment()) {
                failures.add("enrollment_invalidation");
            }
            if (failures.isEmpty()) {
                throw new IllegalStateException("Policy rejection not reproducible");
            }
            return String.join(",", failures);
        }

        private static BiometricPrompt.CryptoObject prepare(PrivateKey key) throws Exception {
            Signature signer = Signature.getInstance("SHA256withECDSA");
            signer.initSign(key);
            return new BiometricPrompt.CryptoObject(signer);
        }
    }
}
