package com.agrosmart.agrosmart_preview;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.security.spec.ECGenParameterSpec;
import java.util.LinkedHashMap;
import java.util.Map;

/** Synthetic QA fixtures. No device or account credentials. Never authorizes login. */
final class BiometricProofChecks {
    private BiometricProofChecks() {}

    private static KeyPair pair(String curve) throws GeneralSecurityException {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec(curve));
        return generator.generateKeyPair();
    }

    private static byte[] sign(KeyPair key, byte[] message) throws GeneralSecurityException {
        Signature signer = Signature.getInstance("SHA256withECDSA");
        signer.initSign(key.getPrivate());
        signer.update(message);
        return signer.sign();
    }

    static Map<String, Boolean> run() throws GeneralSecurityException {
        KeyPair first = pair("secp256r1");
        KeyPair second = pair("secp256r1");
        KeyPair otherCurve = pair("secp384r1");
        byte[] message = "AgroSmartAI.qa.synthetic.challenge.a".getBytes(StandardCharsets.UTF_8);
        byte[] altered = "AgroSmartAI.qa.synthetic.challenge.b".getBytes(StandardCharsets.UTF_8);
        byte[] proof = sign(first, message);
        byte[] corrupt = proof.clone();
        corrupt[0] = 0;
        Map<String, Boolean> checks = new LinkedHashMap<>();
        checks.put("validProof", BiometricProofVerifier.verify(first.getPublic(), message, proof));
        checks.put("wrongKeyRejected", !BiometricProofVerifier.verify(second.getPublic(), message, proof));
        checks.put("alteredPayloadRejected", !BiometricProofVerifier.verify(first.getPublic(), altered, proof));
        checks.put("malformedProofRejected", !BiometricProofVerifier.verify(first.getPublic(), message, corrupt));
        checks.put("wrongCurveRejected", !BiometricProofVerifier.verify(otherCurve.getPublic(), message, sign(otherCurve, message)));
        checks.put("emptyPayloadRejected", !BiometricProofVerifier.verify(first.getPublic(), new byte[0], proof));
        checks.put("oversizedInputRejected", !BiometricProofVerifier.verify(first.getPublic(), new byte[4097], proof)
                && !BiometricProofVerifier.verify(first.getPublic(), message, new byte[73]));
        return checks;
    }
}
