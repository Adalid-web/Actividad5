package com.agrosmart.agrosmart_preview

import android.app.Activity
import android.content.Intent
import android.content.ClipData
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.io.ByteArrayInputStream
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.MediaStore
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** QA-only single-use selection. No persistent URI permission, no file or farm data sent to picker.
 * The Dart host logs out before opening an external activity and authenticates again before read.
 * Full camera output uses a narrow, temporary app-private cache URI. Raw files are
 * removed before the selection is returned to Dart. No thumbnail fallback. */
internal class PlantPhotoDocuments(private val activity: Activity) {
    private val galleryCode = 9511
    private val cameraCode = 9512
    private var pending: MethodChannel.Result? = null
    private var uri: Uri? = null
    private var cameraFile: File? = null
    private var cameraUri: Uri? = null
    private var cameraBytes: ByteArray? = null
    private val captureDir = File(activity.cacheDir, "agrosmart_qa_capture")
    init { if (captureDir.isDirectory) captureDir.listFiles()?.filter { it.isFile && it.name.matches(Regex("capture-[a-zA-Z0-9_-]+\\.jpg")) }?.forEach { it.delete() } }
    private fun releaseCapture() {
        cameraUri?.let { try { activity.revokeUriPermission(it, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) } catch (_: Exception) {} }
        cameraUri=null;cameraFile?.delete();cameraFile=null
    }
    private var generation = 0L
    private var reading = false

    fun handle(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        if (call.arguments != null) { result.error("invalid", "No arguments accepted", null); return }
        when (call.method) {
            "clear" -> { clear(); result.success(true) }
            "gallery", "camera" -> {
                if (pending != null || reading) { result.error("busy", "Photo operation pending", null); return }
                clear(); pending = result
                try {
                    val intent = if (call.method == "camera") {
                        check(captureDir.isDirectory || captureDir.mkdir())
                        val file=File.createTempFile("capture-", ".jpg", captureDir);cameraFile=file
                        val output=FileProvider.getUriForFile(activity,activity.packageName+".qa_capture",file);cameraUri=output
                        Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                            putExtra(MediaStore.EXTRA_OUTPUT,output)
                            clipData=ClipData.newRawUri("photo",output)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        }
                    } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    activity.startActivityForResult(intent, if (call.method == "camera") cameraCode else galleryCode)
                } catch (_: Exception) { clear() }
            }
            "read" -> {
                if (reading || pending != null || (uri == null && cameraBytes == null)) { result.error("missing", "No selected image", null); return }
                val current = generation; val selected = uri; val captured = cameraBytes
                uri = null; cameraBytes = null; reading = true
                Thread {
                    var bytes: ByteArray? = null
                    try { bytes = if (selected != null) readGallery(selected) else captured ?: error("No image") }
                    catch (_: Exception) { /* fixed error, no private path */ }
                    activity.runOnUiThread {
                        reading = false
                        if (current != generation || bytes == null) { bytes?.fill(0); result.error("invalid", "Photo not available", null) }
                        else result.success(bytes)
                    }
                }.start()
            }
            else -> result.notImplemented()
        }
    }
    fun onResult(request: Int, code: Int, intent: Intent?): Boolean {
        if (request != galleryCode && request != cameraCode) return false
        val result = pending ?: return true
        pending = null
        if (code != Activity.RESULT_OK) { releaseCapture(); result.success(false); return true }
        if (request == galleryCode) {
            val chosen = intent?.data
            if (chosen?.scheme != "content") { result.success(false); return true }
            uri = chosen
        } else {
            val file=cameraFile;val output=cameraUri
            if(file==null||output==null){releaseCapture();result.success(false);return true}
            // Revoke the external app's grant before reading, retain only the
            // sanitized bounded JPEG in memory. A killed app leaves only cache;
            // the next QA channel initialization removes orphaned captures.
            try { activity.revokeUriPermission(output, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) } catch (_: Exception) {}
            cameraUri=null;cameraFile=null;reading=true
            val current=generation
            Thread {
                var data:ByteArray?=null
                try { check(file.length() in 1L..(10L*1024*1024));data=file.inputStream().use { source->readBounded(source) }.let { original->try{decode(original)}finally{original.fill(0)} } }
                catch (_: Exception) {} finally { if(file.exists()&&!file.delete()){data?.fill(0);data=null} }
                activity.runOnUiThread {
                    reading=false
                    if(current!=generation||data==null){data?.fill(0);result.success(false)}
                    else{cameraBytes=data;result.success(true)}
                }
            }.start()
            return true
        }
        result.success(true);return true
    }
    private fun readGallery(selected: Uri): ByteArray {
        val resolver = activity.contentResolver
        val input = resolver.openInputStream(selected) ?: error("Unavailable")
        val original=input.use { source->readBounded(source) }
        try { return decode(original) } finally { original.fill(0) }
    }
    private fun readBounded(source:java.io.InputStream):ByteArray {
        val out=ByteArrayOutputStream();val chunk=ByteArray(16384)
        try { while(true){val n=source.read(chunk);if(n<0)break;check(n>0&&out.size()+n<=10*1024*1024);out.write(chunk,0,n)};return out.toByteArray() }
        finally { chunk.fill(0) }
    }
    private fun decode(original:ByteArray):ByteArray {
        val bounds=BitmapFactory.Options().apply { inJustDecodeBounds=true }
        BitmapFactory.decodeByteArray(original,0,original.size,bounds)
        check(bounds.outWidth>=32 && bounds.outHeight>=32 && bounds.outWidth.toLong()*bounds.outHeight<=12_000_000L)
        check(bounds.outMimeType in setOf("image/jpeg","image/png"))
        val options=BitmapFactory.Options().apply { inSampleSize=1;while(maxOf(bounds.outWidth,bounds.outHeight)/inSampleSize>2048)inSampleSize*=2 }
        val bitmap=BitmapFactory.decodeByteArray(original,0,original.size,options) ?: error("Unsupported image")
        var oriented=bitmap
        try {
            // The platform InputStream EXIF reader is available from API 24.
            // Do not silently ignore orientation for JPEG on older releases.
            if(bounds.outMimeType=="image/jpeg"){
                check(Build.VERSION.SDK_INT>=24)
                val orientation=ExifInterface(ByteArrayInputStream(original)).getAttributeInt(ExifInterface.TAG_ORIENTATION,ExifInterface.ORIENTATION_NORMAL)
                val m=Matrix()
                when(orientation){
                    2->m.setScale(-1f,1f)
                    3->m.setRotate(180f)
                    4->m.setScale(1f,-1f)
                    5->{m.setRotate(90f);m.postScale(-1f,1f)}
                    6->m.setRotate(90f)
                    7->{m.setRotate(-90f);m.postScale(-1f,1f)}
                    8->m.setRotate(-90f)
                    0,1->Unit
                    else->error("Orientation")
                }
                if(!m.isIdentity)oriented=Bitmap.createBitmap(bitmap,0,0,bitmap.width,bitmap.height,m,true)
            }
            return sanitize(oriented)
        }finally{if(oriented!==bitmap)oriented.recycle();bitmap.recycle()}
    }
    private fun sanitize(bitmap: Bitmap): ByteArray {
        check(bitmap.width>=32 && bitmap.height>=32 && bitmap.width.toLong()*bitmap.height<=12_000_000L)
        val ratio=minOf(1.0,1024.0/maxOf(bitmap.width,bitmap.height))
        val scaled=if(ratio<1.0)Bitmap.createScaledBitmap(bitmap,(bitmap.width*ratio).toInt(),(bitmap.height*ratio).toInt(),true)else bitmap
        try { val out=ByteArrayOutputStream();check(scaled.compress(Bitmap.CompressFormat.JPEG,85,out));return out.toByteArray().also { check(it.size in 1..2*1024*1024) } }
        finally { if(scaled!==bitmap)scaled.recycle() }
    }
    fun clear() { generation++;uri=null;cameraBytes?.fill(0);cameraBytes=null;releaseCapture();pending?.success(false);pending=null }
}
