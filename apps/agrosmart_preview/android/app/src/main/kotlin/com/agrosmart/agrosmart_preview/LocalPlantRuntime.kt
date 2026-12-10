package com.agrosmart.agrosmart_preview

import android.app.Activity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Default build has no reviewed local model or runtime dependency. */
internal class LocalPlantRuntime(@Suppress("UNUSED_PARAMETER") activity: Activity) {
    fun handle(call: MethodCall,result: MethodChannel.Result) {
        when(call.method){"available" -> result.success(false);"cancel" -> result.success(true);else -> result.error("unavailable","No reviewed offline model",null)}
    }
    fun cancel() {}
}
