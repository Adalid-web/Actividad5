package com.agrosmart.agrosmart_preview

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val idPattern = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
    private var securityLabChannel: MethodChannel? = null
    private val credentialGate by lazy {
        com.agrosmart.hardwareqa.CredentialGate(object : com.agrosmart.hardwareqa.CredentialGate.Store {
            override fun aliases(): Set<String> = java.util.Collections.list(store().aliases()).toSet()
            override fun create(alias: String) {
                check(!store().containsAlias(alias))
                KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
                    init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                        .setKeySize(256).setDigests(KeyProperties.DIGEST_SHA256).build())
                }.generateKey()
            }
            override fun delete(alias: String) { store().deleteEntry(alias) }
            override fun usable(alias: String): Boolean = try {
                mac(store(), alias, "AgroSmartLab.credential.health.v2").size == 32
            } catch (_: Exception) { false }
        })
    }
    private fun store(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun mac(ks: KeyStore, alias: String, payload: String): ByteArray {
        val key = ks.getKey(alias, null) as? SecretKey ?: throw IllegalStateException("Missing QA key")
        check(key.encoded == null)
        return Mac.getInstance("HmacSHA256").apply { init(key) }.doFinal(payload.toByteArray(Charsets.UTF_8))
    }
    @Synchronized private fun anchor(method: String, id: String, payload: String, tag: String?): Any {
        require(idPattern.matches(id) && payload.length in 1..2048)
        val alias = "agrosmart.securitylab.anchor.v1.$id"
        val ks = store()
        if (method == "anchorCreate") {
            check(!ks.containsAlias(alias))
            try {
                KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
                    init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                        .setKeySize(256).setDigests(KeyProperties.DIGEST_SHA256).build())
                }.generateKey()
                return Base64.encodeToString(mac(ks, alias, payload), Base64.NO_WRAP)
            } catch (e: Exception) {
                if (ks.containsAlias(alias)) ks.deleteEntry(alias)
                throw e
            }
        }
        if (method == "anchorAbsent") return !ks.containsAlias(alias)
        if (!ks.containsAlias(alias) || tag == null || tag.length != 44) return false
        val supplied = Base64.decode(tag, Base64.NO_WRAP)
        if (!MessageDigest.isEqual(supplied, mac(ks, alias, payload))) return false
        if (method == "anchorCheck") return true
        check(method == "anchorConsume")
        ks.deleteEntry(alias)
        return !store().containsAlias(alias)
    }
    private var privacyCover: View? = null
    private var activityResumed = false

    private var locationChannel: MethodChannel? = null
    private var privateLocation: PrivateLocation? = null
    private var privateReminderChannel: MethodChannel? = null
    private var reminderPermissionResult: MethodChannel.Result? = null
    private var localPlantChannel: MethodChannel? = null
    private var localPlantRuntime: LocalPlantRuntime? = null
    private var deviceProfileChannel: MethodChannel? = null
    private var photoChannel: MethodChannel? = null
    private var photoDocuments: PlantPhotoDocuments? = null
    private var portableChannel: MethodChannel? = null
    private var documents: PortableDocuments? = null
    private var biometricQaChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (packageName in setOf("com.agrosmart.fullstackqa", "com.agrosmart.syncqa", "com.agrosmart.servicesqa", "com.agrosmart.insightsqa", "com.agrosmart.conversationsqa", "com.agrosmart.libraryqa", "com.agrosmart.inventoryqa", "com.agrosmart.modelqa", "com.agrosmart.activity5qa") && (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            securityLabChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.agrosmart.securitylab/v1").also { c ->
                c.setMethodCallHandler { call, result ->
                    try {
                        when (call.method) {
                            "anchorCreate", "anchorCheck", "anchorConsume", "anchorAbsent" -> result.success(anchor(call.method,
                                call.argument<String>("id") ?: "", call.argument<String>("payload") ?: "", call.argument<String>("mac")))
                            "credentialMigrateLegacy" -> {
                                require(packageName in setOf("com.agrosmart.syncqa", "com.agrosmart.servicesqa", "com.agrosmart.insightsqa", "com.agrosmart.conversationsqa", "com.agrosmart.libraryqa", "com.agrosmart.inventoryqa", "com.agrosmart.modelqa"))
                                result.success(credentialGate.migrateLegacy(call.argument<String>("id") ?: "", call.argument<String>("verifier") ?: ""))
                            }
                            "credentialEnroll" -> result.success(credentialGate.enroll(call.argument<String>("id") ?: "", call.argument<String>("verifier") ?: ""))
                            "credentialCheck" -> result.success(credentialGate.check(call.argument<String>("id") ?: "", call.argument<String>("verifier") ?: ""))
                            "credentialRotate" -> result.success(credentialGate.rotate(call.argument<String>("id") ?: "", call.argument<String>("verifier") ?: "", call.argument<String>("replacement") ?: ""))
                            "credentialPrepare", "credentialIsPrepared", "credentialConsumePrepared", "credentialFinish" -> {
                                val id = call.argument<String>("id") ?: ""
                                val old = call.argument<String>("verifier") ?: ""
                                val replacement = call.argument<String>("replacement") ?: ""
                                val op = call.argument<String>("operation") ?: ""
                                val event = call.argument<String>("event") ?: ""
                                val recovery = event == "local.account.password_recovered"
                                require(idPattern.matches(op))
                                val alias = "agrosmart.securitylab.anchor.v1.$op"
                                val value = when (call.method) {
                                    "credentialPrepare" -> {
                                        if (recovery) {
                                            val payload = call.argument<String>("payload") ?: ""
                                            val tag = call.argument<String>("mac") ?: ""
                                            val fields = org.json.JSONArray(payload)
                                            val credentialTag = Base64.encodeToString(MessageDigest.getInstance("SHA-256")
                                                .digest(("AgroSmartAI.recovery.credential.v1\n" + old).toByteArray(Charsets.UTF_8)), Base64.URL_SAFE or Base64.NO_WRAP)
                                            require(fields.length() == 7 && fields.getString(0) == "AgroSmartLab.anchor.v1" &&
                                                fields.getString(1) == id && fields.getString(3) == op && fields.getString(5) == credentialTag)
                                            // Commit intent first, but only after the exact current recovery key is verified.
                                            // The marker binds op (the enrollment ID) and the credential revision.
                                            check(anchor("anchorCheck", op, payload, tag) == true)
                                        }
                                        credentialGate.prepare(id, old, replacement, op, event)
                                    }
                                    "credentialIsPrepared" -> credentialGate.isPrepared(id, old, replacement, op, event)
                                    "credentialConsumePrepared" -> {
                                        check(recovery && credentialGate.isPrepared(id, old, replacement, op, event))
                                        val ks = store()
                                        if (ks.containsAlias(alias)) ks.deleteEntry(alias)
                                        !store().containsAlias(alias)
                                    }
                                    else -> {
                                        if (recovery) check(!store().containsAlias(alias))
                                        credentialGate.finish(id, old, replacement, op, event)
                                    }
                                }
                                result.success(value)
                            }
                            "credentialDisposeFixture" -> result.success(credentialGate.disposeFixture(call.argument<String>("id") ?: ""))
                            else -> result.notImplemented()
                        }
                    } catch (_: Exception) { result.error("qa_denied", "QA operation denied", null) }
                }
            }
        }
        if (packageName in setOf("com.agrosmart.servicesqa", "com.agrosmart.insightsqa", "com.agrosmart.conversationsqa", "com.agrosmart.libraryqa", "com.agrosmart.inventoryqa", "com.agrosmart.modelqa") && (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            val photos=PlantPhotoDocuments(this);photoDocuments=photos
            photoChannel=MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"com.agrosmart/plant_photo_v1").also { it.setMethodCallHandler { call,result -> photos.handle(call,result) } }
        }
        if (packageName in setOf("com.agrosmart.insightsqa", "com.agrosmart.conversationsqa", "com.agrosmart.libraryqa", "com.agrosmart.inventoryqa", "com.agrosmart.modelqa") && (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            val runtime=LocalPlantRuntime(this);localPlantRuntime=runtime
            localPlantChannel=MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"com.agrosmart/plant_local_v1").also { channel -> channel.setMethodCallHandler { call,result ->
                if(call.method=="analyze"&&!activityResumed)result.error("unavailable","App is not active",null)else runtime.handle(call,result)
            } }
            deviceProfileChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.agrosmart/device_profile_v1").also { channel ->
                channel.setMethodCallHandler { call, result ->
                    if (call.method != "read" || call.arguments != null) result.notImplemented()
                    else try {
                        val am = getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                        val ui = getSystemService(android.content.Context.UI_MODE_SERVICE) as android.app.UiModeManager
                        result.success(mapOf("tv" to (ui.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION), "lowRam" to am.isLowRamDevice, "memoryClassMiB" to am.memoryClass))
                    } catch (_: Exception) { result.error("unavailable", "Device profile unavailable", null) }
                }
            }
        }
        if (packageName == "com.agrosmart.modelqa" && (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            val location=PrivateLocation(this) { activityResumed && hasWindowFocus() };privateLocation=location
            locationChannel=MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"com.agrosmart/private_location_v1").also { c -> c.setMethodCallHandler { call,result ->
                if (call.arguments!=null) result.error("invalid_arguments","No arguments accepted",null)
                else when(call.method){"permission" -> location.permission(result);"locate" -> location.locate(result);"cancel" -> {location.cancel();result.success(null)};else -> result.notImplemented()}
            } }
        }
        if (PrivateReminder.allowed(this)) {
            privateReminderChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.agrosmart/private_reminder_v1").also { channel -> channel.setMethodCallHandler { call, result ->
                try {
                    if (!activityResumed) { result.error("unavailable", "Foreground required", null) }
                    else when (call.method) {
                        "permission" -> {
                            if (PrivateReminder.permission(this)) result.success(true)
                            else if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED && reminderPermissionResult == null) {
                                reminderPermissionResult = result
                                try { requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), PrivateReminder.REQUEST) } catch (e: Exception) { reminderPermissionResult = null; throw e }
                            } else result.success(false)
                        }
                        "schedule" -> result.success(PrivateReminder.schedule(this, call.argument<Number>("utcMillis")?.toLong() ?: 0L, call.argument<Number>("slot")?.toInt() ?: 0, call.argument<Number>("days")?.toInt() ?: 0))
                        "cancel" -> { PrivateReminder.cancel(this, call.argument<Number>("slot")?.toInt() ?: 0); result.success(null) }
                        "cancelAll" -> { PrivateReminder.cancelAll(this); result.success(null) }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) { result.error("unavailable", "Reminder unavailable", null) }
            } }
        }
        val doc = PortableDocuments(this)
        documents = doc
        portableChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.agrosmart/portable_documents_v1").also { channel ->
            channel.setMethodCallHandler { call, result -> doc.handle(call, result) }
        }
        // No channel in non-debuggable builds. Fixed synthetic diagnostics only:
        // no caller-controlled key aliases, account data, or login operations.
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) == 0) return
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.agrosmart.qa/biometric_native_v1")
        biometricQaChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method != "proofChecks" && call.method != "keyProbe") {
                result.notImplemented()
            } else if (call.arguments != null) {
                result.error("invalid_arguments", "No arguments accepted", null)
            } else {
                val context = applicationContext
                Thread {
                    try {
                        val value: Any = if (call.method == "proofChecks") {
                            BiometricProofChecks.run()
                        } else {
                            AndroidBiometricKeyBackend.probe(context)
                        }
                        runOnUiThread { result.success(value) }
                    } catch (_: Exception) {
                        // Do not leak exception details, keys or device information.
                        runOnUiThread { result.error("qa_native_failed", "Native diagnostic failed", null) }
                    }
                }.start()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PrivateLocation.REQUEST) privateLocation?.permissionResult()
        if (requestCode == PrivateReminder.REQUEST) {
            val pending = reminderPermissionResult; reminderPermissionResult = null
            pending?.success(PrivateReminder.permission(this))
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        privateLocation?.dispose();privateLocation=null;locationChannel?.setMethodCallHandler(null);locationChannel=null
        reminderPermissionResult?.success(false); reminderPermissionResult = null
        privateReminderChannel?.setMethodCallHandler(null); privateReminderChannel = null
        securityLabChannel?.setMethodCallHandler(null)
        securityLabChannel = null
        localPlantRuntime?.cancel();localPlantRuntime=null
        localPlantChannel?.setMethodCallHandler(null);localPlantChannel=null
        deviceProfileChannel?.setMethodCallHandler(null)
        deviceProfileChannel = null
        photoChannel?.setMethodCallHandler(null)
        photoChannel=null;photoDocuments?.clear();photoDocuments=null
        portableChannel?.setMethodCallHandler(null)
        portableChannel = null
        documents?.dispose()
        documents = null
        biometricQaChannel?.setMethodCallHandler(null)
        biometricQaChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (photoDocuments?.onResult(requestCode, resultCode, data) != true && documents?.onResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Protect captured content before Flutter renders sensitive data.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
        val content = findViewById<ViewGroup>(android.R.id.content)
        val cover = View(this).apply {
            setBackgroundColor(Color.WHITE)
            isClickable = true
            contentDescription = "Contenido protegido"
            elevation = 24f * resources.displayMetrics.density
            visibility = View.VISIBLE
        }
        content.addView(cover, ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        privacyCover = cover
        updatePrivacyCover()
    }

    private fun updatePrivacyCover() {
        privacyCover?.visibility = if (activityResumed && hasWindowFocus()) {
            View.GONE
        } else {
            View.VISIBLE
        }
    }

    override fun onResume() {
        super.onResume()
        activityResumed = true
        updatePrivacyCover()
    }

    override fun onPause() {
        activityResumed = false
        privateLocation?.cancel()
        localPlantRuntime?.cancel()
        updatePrivacyCover()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) { privacyCover?.visibility = View.VISIBLE;privateLocation?.cancel() }
        super.onWindowFocusChanged(hasFocus)
        updatePrivacyCover()
    }
}
