package com.velodireto.app

import androidx.annotation.NonNull
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.platform.ComposeView
import com.amplifyframework.auth.AWSCredentials
import com.amplifyframework.auth.AWSCredentialsProvider
import com.amplifyframework.auth.AuthException
import com.amplifyframework.core.Consumer
import com.amplifyframework.ui.liveness.ui.FaceLivenessDetector
import com.amplifyframework.ui.liveness.ui.LivenessColorScheme

class MainActivity : FlutterFragmentActivity() {
    private var activeLivenessResult: MethodChannel.Result? = null
    private var activeLivenessView: ComposeView? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.velodireto.app/face_liveness",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(android.os.Build.VERSION.SDK_INT >= 24)
                "start" -> startLiveness(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun startLiveness(call: MethodCall, result: MethodChannel.Result) {
        if (activeLivenessResult != null) {
            result.error("busy", "Já existe uma verificação em andamento", null)
            return
        }

        try {
            val sessionId = call.argument<String>("sessionId")?.takeIf(String::isNotBlank)
                ?: throw IllegalArgumentException("Sessao de liveness invalida")
            val credentials = credentialsFrom(call)
            activeLivenessResult = result

            val view = ComposeView(this).apply {
                setContent {
                    MaterialTheme(colorScheme = LivenessColorScheme.default()) {
                        FaceLivenessDetector(
                            sessionId = sessionId,
                            region = credentials.region,
                            credentialsProvider = credentials.provider,
                            onComplete = { finishLiveness(result, null) },
                            onError = { error ->
                                finishLiveness(result, error.message ?: "Verificacao facial nao concluida")
                            },
                        )
                    }
                }
            }
            activeLivenessView = view
            findViewById<ViewGroup>(android.R.id.content).addView(
                view,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        } catch (e: Exception) {
            activeLivenessResult = null
            result.error("liveness_unavailable", e.message ?: "Liveness indisponivel", null)
        }
    }

    private fun credentialsFrom(call: MethodCall): NativeLivenessCredentials {
        val accessKeyId = call.argument<String>("accessKeyId")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Credencial temporaria ausente")
        val secretAccessKey = call.argument<String>("secretAccessKey")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Credencial temporaria ausente")
        val sessionToken = call.argument<String>("sessionToken")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Token temporario ausente")
        val region = call.argument<String>("region")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Regiao AWS ausente")
        val expiration = java.time.Instant.parse(
            call.argument<String>("expiration") ?: throw IllegalArgumentException("Expiracao ausente"),
        )
        if (!expiration.isAfter(java.time.Instant.now())) {
            throw IllegalArgumentException("Credenciais temporarias expiradas")
        }
        val credentials = AWSCredentials.createAWSCredentials(
            accessKeyId,
            secretAccessKey,
            sessionToken,
            expiration.epochSecond,
        ) ?: throw IllegalArgumentException("Credenciais temporarias invalidas")

        val provider = object : AWSCredentialsProvider<AWSCredentials> {
            override fun fetchAWSCredentials(
                onSuccess: Consumer<AWSCredentials>,
                onError: Consumer<AuthException>,
            ) {
                onSuccess.accept(credentials)
            }
        }
        return NativeLivenessCredentials(region, provider)
    }

    private fun finishLiveness(result: MethodChannel.Result, error: String?) {
        runOnUiThread {
            if (activeLivenessResult !== result) return@runOnUiThread
            activeLivenessResult = null
            activeLivenessView?.let { view ->
                (view.parent as? ViewGroup)?.removeView(view)
            }
            activeLivenessView = null
            if (error == null) result.success(null)
            else result.error("liveness_failed", error, null)
        }
    }

    override fun onDestroy() {
        activeLivenessView?.let { view ->
            (view.parent as? ViewGroup)?.removeView(view)
        }
        activeLivenessView = null
        activeLivenessResult?.error("cancelled", "Verificacao interrompida", null)
        activeLivenessResult = null
        super.onDestroy()
    }
}

private data class NativeLivenessCredentials(
    val region: String,
    val provider: AWSCredentialsProvider<AWSCredentials>,
)
