package `in`.thehiveminds.hivehub

import android.app.Activity
import android.content.Intent
import android.content.IntentSender
import android.view.WindowManager
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "in.thehiveminds.hivehub/security"
    private var googleAuthorization: MethodChannel.Result? = null
    private var requestedScope: Scope? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "setSecure") {
                val secure = call.argument<Boolean>("secure") ?: false
                if (secure) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.thehiveminds.hivehub/google")
            .setMethodCallHandler { call, result ->
                if (call.method == "authorize") {
                    val scope = when (call.argument<String>("provider")) {
                        "gsc" -> "https://www.googleapis.com/auth/webmasters.readonly"
                        "ga4" -> "https://www.googleapis.com/auth/analytics.readonly"
                        else -> null
                    }
                    if (scope == null) result.error("unsupported", "Unknown Google provider", null)
                    else authorizeGoogle(Scope(scope), result)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun authorizeGoogle(scope: Scope, result: MethodChannel.Result) {
        if (googleAuthorization != null) {
            result.error("busy", "Google authorization is already open", null)
            return
        }
        googleAuthorization = result
        requestedScope = scope
        val request = AuthorizationRequest.builder().setRequestedScopes(listOf(scope)).build()
        Identity.getAuthorizationClient(this).authorize(request)
            .addOnSuccessListener(this) { authorization ->
                val pending = authorization.pendingIntent
                if (pending == null) {
                    finishGoogle(authorization)
                } else {
                    try {
                        startIntentSenderForResult(pending.intentSender, GOOGLE_REQUEST, null, 0, 0, 0)
                    } catch (_: IntentSender.SendIntentException) {
                        failGoogle("consent", "Could not open Google consent")
                    }
                }
            }
            .addOnFailureListener(this) {
                failGoogle("authorization", "Google authorization failed")
            }
    }

    @Deprecated("Uses the embedded FlutterActivity result callback.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != GOOGLE_REQUEST) return
        if (resultCode != Activity.RESULT_OK || data == null) {
            failGoogle("cancelled", "Google authorization was cancelled")
            return
        }
        try {
            finishGoogle(Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data))
        } catch (_: ApiException) {
            failGoogle("authorization", "Google authorization failed")
        }
    }

    private fun finishGoogle(authorization: AuthorizationResult) {
        val token = authorization.accessToken
        val requiredScope = requestedScope?.scopeUri
        if (token.isNullOrBlank() || requiredScope == null || requiredScope !in authorization.grantedScopes) {
            failGoogle("scope", "Google permission was not granted")
            return
        }
        googleAuthorization?.success(token)
        googleAuthorization = null
        requestedScope = null
    }

    private fun failGoogle(code: String, message: String) {
        googleAuthorization?.error(code, message, null)
        googleAuthorization = null
        requestedScope = null
    }

    companion object {
        private const val GOOGLE_REQUEST = 7612
    }
}
