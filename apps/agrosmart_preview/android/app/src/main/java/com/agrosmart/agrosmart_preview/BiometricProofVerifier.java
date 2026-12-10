package com.agrosmart.agrosmart_preview;

import java.security.AlgorithmParameters;
import java.security.GeneralSecurityException;
import java.security.PublicKey;
import java.security.Signature;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.ECParameterSpec;

/** Signature primitive only. The caller must retrieve the trusted enrolled key,
 * consume the challenge, and revalidate account, credential, expiry and lifecycle.
 * This class never grants access or creates a session. */
final class BiometricProofVerifier {
    private BiometricProofVerifier() {}

    static boolean verify(PublicKey trustedKey, byte[] payload, byte[] proof) {
        if (!(trustedKey instanceof ECPublicKey) || payload == null || proof == null
                || payload.length == 0 || payload.length > 4096
                || proof.length < 8 || proof.length > 72) {
            return false;
        }
        try {
            AlgorithmParameters parameters = AlgorithmParameters.getInstance("EC");
            parameters.init(new ECGenParameterSpec("secp256r1"));
            ECParameterSpec expected = parameters.getParameterSpec(ECParameterSpec.class);
            ECParameterSpec actual = ((ECPublicKey) trustedKey).getParams();
            if (actual == null || !expected.getCurve().equals(actual.getCurve())
                    || !expected.getGenerator().equals(actual.getGenerator())
                    || !expected.getOrder().equals(actual.getOrder())
                    || expected.getCofactor() != actual.getCofactor()) {
                return false;
            }
            Signature verifier = Signature.getInstance("SHA256withECDSA");
            verifier.initVerify(trustedKey);
            verifier.update(payload);
            return verifier.verify(proof);
        } catch (GeneralSecurityException | RuntimeException rejected) {
            return false;
        }
    }
}
