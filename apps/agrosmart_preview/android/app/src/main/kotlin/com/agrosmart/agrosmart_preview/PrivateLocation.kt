package com.agrosmart.agrosmart_preview

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel

// Foreground one-shot position. No background permission, cached store or network call.
class PrivateLocation(private val activity: Activity, private val visible: () -> Boolean) {
    companion object { const val REQUEST = 7620 }
    private val handler = Handler(Looper.getMainLooper())
    private var signal: CancellationSignal? = null
    private var pending: MethodChannel.Result? = null
    private var permissionPending: MethodChannel.Result? = null
    fun permitted(): Boolean = activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)==PackageManager.PERMISSION_GRANTED || activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==PackageManager.PERMISSION_GRANTED
    fun permission(result: MethodChannel.Result) {
        if (!visible()) { result.success(false);return }
        if (permitted()) { result.success(true);return }
        if (permissionPending!=null) { result.error("unavailable","Permission request pending",null);return }
        permissionPending=result
        try { activity.requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION,Manifest.permission.ACCESS_FINE_LOCATION),REQUEST) }
        catch (_:Exception) { permissionPending=null;result.success(false) }
    }
    fun permissionResult() { val cb=permissionPending;permissionPending=null;cb?.success(permitted()) }
    fun locate(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT<30 || !visible() || !permitted() || pending!=null) { result.error("unavailable","Foreground location unavailable",null);return }
        try {
            val manager=activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val precise=activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==PackageManager.PERMISSION_GRANTED
            val provider=if (precise&&manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) LocationManager.GPS_PROVIDER else LocationManager.NETWORK_PROVIDER
            if (!manager.isProviderEnabled(provider)) { result.success(null);return }
            val request=CancellationSignal();signal=request;pending=result
            handler.postDelayed({ if (signal===request) cancel() },20_000)
            manager.getCurrentLocation(provider,request,activity.mainExecutor) { fix ->
                if (signal!==request) return@getCurrentLocation
                val age=if (fix==null) Long.MAX_VALUE else SystemClock.elapsedRealtimeNanos()-fix.elapsedRealtimeNanos
                val value=if (visible()&&permitted()&&fix!=null&&fix.hasAccuracy()&&fix.accuracy in 0f..1000f&&age in 0L..60_000_000_000L&&fix.latitude.isFinite()&&fix.longitude.isFinite()) mapOf("latitude" to fix.latitude,"longitude" to fix.longitude,"accuracyMeters" to fix.accuracy.toDouble()) else null
                val cb=pending;pending=null;signal=null;cb?.success(value)
            }
        } catch (_:Exception) { if (pending===result) cancel() else result.error("unavailable","Location unavailable",null) }
    }
    fun cancel() { val cb=pending;pending=null;val old=signal;signal=null;old?.cancel();cb?.success(null) }
    fun dispose() { cancel();permissionPending?.success(false);permissionPending=null;handler.removeCallbacksAndMessages(null) }
}
