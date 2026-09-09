package com.velodireto.app

import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Ponte Flutter ↔ AWS Rekognition Face Liveness (Android SDK).
 *
 * A sessão de liveness é CRIADA NO BACKEND (StartFaceLiveDetectionSession) e
 * passada aqui como `sessionId`. A UI nativa da AWS roda o desafio anti-spoofing.
 *
 * ⚠️ IMPORTANTE: Usa reflexão para carregar as classes do
 * aws-android-sdk-rekognition-liveness APENAS se o AAR estiver presente.
 * Se NÃO estiver no build, cai no catch e reporta "unavailable".
 *
 * Dependência Gradle correta:
 *   implementation("com.amazonaws:aws-android-sdk-rekognition-liveness:2.76.1")
 */
class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.velodireto.app/face_liveness")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> {
                        val supported = runCatching {
                            Class.forName("com.amazonaws.services.rekognition.liveness.FaceLiveness")
                            true
                        }.getOrDefault(false)
                        result.success(supported)
                    }
                    "start" -> {
                        val sessionId = call.argument<String>("sessionId")
                        if (sessionId.isNullOrBlank()) {
                            result.error("invalid_session",
                                "Sessao de liveness invalida", null)
                            return@setMethodCallHandler
                        }
                        startLiveness(sessionId, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startLiveness(sessionId: String, result: MethodChannel.Result) {
        try {
            // ---- Verifica se o SDK Liveness está disponível em runtime ----
            runCatching {
                Class.forName("com.amazonaws.services.rekognition.liveness.FaceLiveness")
            }.getOrElse {
                result.error("unavailable",
                    "SDK de liveness nao embutido neste build. Adicione a dependencia " +
                    "com.amazonaws:aws-android-sdk-rekognition-liveness:2.76.1", null)
                return
            }

            // Nunca use chaves AWS estaticas no APK. O SDK oficial deve ser
            // conectado a um Cognito Identity Pool com credenciais temporarias.
            result.error("unavailable",
                "Liveness requer Cognito Identity Pool com credenciais temporarias.", null)

        } catch (e: Exception) {
            result.error("unavailable",
                "SDK de liveness nao disponivel: ${e.message}", null)
        }
    }

}
