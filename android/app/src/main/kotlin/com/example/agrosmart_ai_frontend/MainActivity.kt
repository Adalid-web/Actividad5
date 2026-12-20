package com.example.agrosmart_ai_frontend

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agrosmart/actualizacion")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installation_id" -> {
                            val preferencias = getSharedPreferences("agro_update", Context.MODE_PRIVATE)
                            val existente = preferencias.getString("installation_id", null)
                            val identificador = existente ?: UUID.randomUUID().toString()
                            if (existente == null) preferencias.edit().putString("installation_id", identificador).apply()
                            result.success(identificador)
                        }
                        "version" -> {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            result.success(if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong())
                        }
                        "instalar" -> {
                            val archivo = File(cacheDir, "agro_updates/actualizacion.apk")
                            val esperado = call.argument<Number>("codigo")?.toLong()
                            val info = packageManager.getPackageArchiveInfo(archivo.path, 0)
                            val instalada = packageManager.getPackageInfo(packageName, 0)
                            val actual = if (Build.VERSION.SDK_INT >= 28) instalada.longVersionCode else instalada.versionCode.toLong()
                            val nueva = if (Build.VERSION.SDK_INT >= 28) info?.longVersionCode else info?.versionCode?.toLong()
                            if (info?.packageName != packageName || nueva == null || nueva != esperado || nueva <= actual) {
                                result.error("APK_INVALIDO", "Actualización inválida", null)
                            } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                                result.success(false)
                            } else {
                                val uri = FileProvider.getUriForFile(this, "$packageName.updates", archivo)
                                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                result.success(true)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("APK_ERROR", "No se pudo instalar", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agrosmart/conectividad")
            .setMethodCallHandler { call, result ->
                val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                when (call.method) {
                    "consultar" -> {
                        val estado = inspeccionarRed(manager)
                        result.success(estado["tipo"])
                    }
                    "detalle" -> {
                        result.success(inspeccionarRed(manager))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun inspeccionarRed(manager: ConnectivityManager): Map<String, Any?> {
        var ethernetNet: Network? = null
        var ethernetCaps: NetworkCapabilities? = null
        var activeNet: Network? = manager.activeNetwork
        var activeCaps: NetworkCapabilities? = activeNet?.let { manager.getNetworkCapabilities(it) }

        // Prioriza Ethernet real aunque esté en LAN local sin salida validada a Internet.
        @Suppress("DEPRECATION")
        for (net in manager.allNetworks) {
            val caps = manager.getNetworkCapabilities(net) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) {
                ethernetNet = net
                ethernetCaps = caps
                break
            }
        }

        val elegida = ethernetNet ?: activeNet
        val caps = ethernetCaps ?: activeCaps
        val ethernetConectado = ethernetNet != null
        val tieneInternet = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        val validada = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        val medida = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == false

        val tipo = when {
            ethernetConectado && validada -> "ethernet"
            ethernetConectado -> "ethernet_local"
            !validada -> "sin_internet"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true -> "wifi"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true -> "datos"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true -> "internet"
            else -> "internet"
        }

        val props = elegida?.let { manager.getLinkProperties(it) }
        val ipLocal = props?.linkAddresses
            ?.mapNotNull { it.address }
            ?.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
            ?.hostAddress
        val interfaz = props?.interfaceName
        val bajadaKbps = caps?.linkDownstreamBandwidthKbps ?: 0
        val velocidadMbps = if (bajadaKbps > 0) bajadaKbps / 1000 else null

        return mapOf(
            "tipo" to tipo,
            "ethernetConectado" to ethernetConectado,
            "tieneInternet" to (tieneInternet && validada),
            "redLocal" to (ethernetConectado && !validada),
            "medida" to medida,
            "interfaz" to interfaz,
            "ipLocal" to ipLocal,
            "velocidadMbps" to velocidadMbps,
        )
    }
}
