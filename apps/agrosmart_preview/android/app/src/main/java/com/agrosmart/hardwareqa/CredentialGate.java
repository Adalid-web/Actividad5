package com.agrosmart.hardwareqa;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Set;
import java.util.HashSet;

/** QA only. File rollback resistance, not trusted hardware rollback resistance. */
public final class CredentialGate {
    public interface Store {
        Set<String> aliases() throws Exception;
        void create(String alias) throws Exception;
        void delete(String alias) throws Exception;
        boolean usable(String alias) throws Exception;
    }
    private final Store store;
    public CredentialGate(Store store) { this.store = store; }
    private String prefix(String id) {
        if (id == null || !id.matches("[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"))
            throw new IllegalArgumentException("Invalid synthetic account");
        return "agrosmart.securitylab.credential.v2." + id + ".";
    }
    private String revision(String prefix, String verifier) throws Exception {
        if (verifier == null || verifier.length() < 20 || verifier.length() > 1024)
            throw new IllegalArgumentException("Invalid verifier");
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(("AgroSmartLab.credential.v2\n" + prefix + "\n" + verifier).getBytes(StandardCharsets.UTF_8));
        StringBuilder hex = new StringBuilder();
        for (byte value : digest) hex.append(String.format(java.util.Locale.ROOT, "%02x", value & 255));
        return prefix + "revision." + hex;
    }
    private Set<String> owned(String prefix) throws Exception {
        Set<String> result = new HashSet<>();
        for (String alias : store.aliases()) if (alias.startsWith(prefix)) result.add(alias);
        return result;
    }
    private boolean current(String prefix, String alias) throws Exception {
        Set<String> keys = owned(prefix);
        return keys.size() == 2 && keys.contains(prefix + "initialized") && keys.contains(alias)
            && store.usable(prefix + "initialized") && store.usable(alias);
    }
    // Registration ONLY. No re-enrollment or repair of an existing identity.
    public synchronized boolean enroll(String id, String verifier) throws Exception {
        String p = prefix(id), alias = revision(p, verifier);
        if (!owned(p).isEmpty()) return false;
        store.create(p + "initialized");
        store.create(alias);
        return current(p, alias);
    }
    // Explicit legacy enrollment ONLY after the caller verifies the existing
    // password and commits an audit intent. This cannot establish whether a
    // formerly unanchored verifier was rolled back before first enrollment.
    // The migration marker is bound to the exact verifier; an existing
    // initialized identity can NEVER enter this path without that marker.
    public synchronized boolean migrateLegacy(String id, String verifier) throws Exception {
        String p = prefix(id), alias = revision(p, verifier);
        String mark = p + "migration." + alias.substring((p + "revision.").length());
        Set<String> keys = owned(p);
        if (keys.isEmpty()) { store.create(mark); keys = owned(p); }
        Set<String> allowed = new HashSet<>();
        allowed.add(mark); allowed.add(p + "initialized"); allowed.add(alias);
        if (!keys.contains(mark) || !allowed.containsAll(keys)) return false;
        for (String key : keys) if (!store.usable(key)) return false;
        if (!keys.contains(p + "initialized")) store.create(p + "initialized");
        if (!owned(p).contains(alias)) store.create(alias);
        keys = owned(p);
        if (!keys.equals(allowed)) return false;
        for (String key : keys) if (!store.usable(key)) return false;
        store.delete(mark);
        return current(p, alias);
    }
    public synchronized boolean check(String id, String verifier) throws Exception {
        String p = prefix(id);
        return current(p, revision(p, verifier));
    }
    public synchronized boolean rotate(String id, String previous, String replacement) throws Exception {
        String p = prefix(id), oldAlias = revision(p, previous), newAlias = revision(p, replacement);
        if (oldAlias.equals(newAlias) || !current(p, oldAlias)) return false;
        // Retire first. On any interruption the old revision must never be recreated.
        store.delete(oldAlias);
        if (owned(p).contains(oldAlias)) return false;
        store.create(newAlias);
        return current(p, newAlias);
    }
    // A prepared transition is a native commit intent. While it exists,
    // neither revision authenticates (current() requires exactly two keys).
    // It binds the complete journal tuple, not merely a candidate verifier.
    private String pending(String p, String oldAlias, String newAlias, String op, String event) throws Exception {
        if (op == null || !op.matches("[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}") ||
            !("local.account.password_changed".equals(event) || "local.account.password_recovered".equals(event)) || oldAlias.equals(newAlias))
            throw new IllegalArgumentException("Invalid transition");
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(("AgroSmartLab.pending.v1\n" + p + "\n" + oldAlias + "\n" + newAlias + "\n" + op + "\n" + event).getBytes(StandardCharsets.UTF_8));
        StringBuilder hex = new StringBuilder();
        for (byte b : digest) hex.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        return p + "pending." + hex;
    }
    private boolean prepared(String p, String oldAlias, String newAlias, String mark) throws Exception {
        Set<String> keys = owned(p);
        Set<String> permitted = new HashSet<>();
        permitted.add(p + "initialized"); permitted.add(oldAlias); permitted.add(newAlias); permitted.add(mark);
        if (!permitted.containsAll(keys) || !keys.contains(p + "initialized") || !keys.contains(mark) ||
            !(keys.contains(oldAlias) || keys.contains(newAlias))) return false;
        for (String k : keys) if (!store.usable(k)) return false;
        return true;
    }
    public synchronized boolean prepare(String id, String previous, String replacement, String op, String event) throws Exception {
        String p = prefix(id), oldAlias = revision(p, previous), newAlias = revision(p, replacement);
        String mark = pending(p, oldAlias, newAlias, op, event);
        if (prepared(p, oldAlias, newAlias, mark)) return true;
        if (!current(p, oldAlias)) return false;
        store.create(mark);
        return prepared(p, oldAlias, newAlias, mark);
    }
    public synchronized boolean isPrepared(String id, String previous, String replacement, String op, String event) throws Exception {
        String p = prefix(id), oldAlias = revision(p, previous), newAlias = revision(p, replacement);
        return prepared(p, oldAlias, newAlias, pending(p, oldAlias, newAlias, op, event));
    }
    // Called only AFTER the encrypted SQLite transaction has committed.
    // Every interrupted native step is resumable without recreating oldAlias.
    public synchronized boolean finish(String id, String previous, String replacement, String op, String event) throws Exception {
        String p = prefix(id), oldAlias = revision(p, previous), newAlias = revision(p, replacement);
        String mark = pending(p, oldAlias, newAlias, op, event);
        if (!prepared(p, oldAlias, newAlias, mark)) return false;
        if (!owned(p).contains(newAlias)) store.create(newAlias);
        if (!prepared(p, oldAlias, newAlias, mark) || !store.usable(newAlias)) return false;
        if (owned(p).contains(oldAlias)) store.delete(oldAlias);
        if (owned(p).contains(oldAlias) || !prepared(p, oldAlias, newAlias, mark)) return false;
        store.delete(mark);
        return current(p, newAlias);
    }
    // ONLY called when disposing a disposable synthetic fixture. Not a recovery path.
    public synchronized boolean disposeFixture(String id) throws Exception {
        String p = prefix(id);
        for (String alias : owned(p)) store.delete(alias);
        return owned(p).isEmpty();
    }
}
