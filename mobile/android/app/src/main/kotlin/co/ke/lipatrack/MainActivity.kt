package co.ke.lipatrack

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val contactPickerRequestCode = 49072
    private var contactPickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "co.ke.lipatrack/phone_contacts"
        ).setMethodCallHandler { call, result ->
            if (call.method != "pickPhoneContact") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (contactPickerResult != null) {
                result.error("CONTACT_PICK_IN_PROGRESS", "A contact picker is already open.", null)
                return@setMethodCallHandler
            }
            contactPickerResult = result
            try {
                val intent = Intent(
                    Intent.ACTION_PICK,
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI
                )
                intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivityForResult(intent, contactPickerRequestCode)
            } catch (error: ActivityNotFoundException) {
                contactPickerResult = null
                result.error("CONTACT_PICK_UNAVAILABLE", "No phone contacts app is available.", null)
            } catch (error: SecurityException) {
                contactPickerResult = null
                result.error("CONTACT_PICK_FAILED", "Phone contact access was denied.", null)
            }
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != contactPickerRequestCode) return

        val result = contactPickerResult ?: return
        contactPickerResult = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return
        }

        try {
            val columns = arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER
            )
            val cursor = contentResolver.query(data.data!!, columns, null, null, null)
                ?: throw IllegalStateException("Could not read the selected contact.")
            cursor.use {
                if (!it.moveToFirst()) {
                    result.success(null)
                    return
                }
                result.success(
                    mapOf(
                        "name" to it.getString(0).orEmpty(),
                        "phone" to it.getString(1).orEmpty()
                    )
                )
            }
        } catch (error: Exception) {
            result.error("CONTACT_PICK_FAILED", "Could not read the selected contact: ${error.message ?: "contacts provider error"}", null)
        }
    }
}
