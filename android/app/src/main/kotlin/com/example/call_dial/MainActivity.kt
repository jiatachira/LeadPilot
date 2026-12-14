package com.example.call_dial

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.provider.CallLog
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val ringtoneChannelName = "com.example.call_dial/ringtone"
    private val callerIdChannelName = "com.example.call_dial/caller_id"
    private val smsChannelName = "com.example.call_dial/sms"
    private val speechChannelName = "com.example.call_dial/speech"
    private var ringtone: Ringtone? = null

    private var pendingPhonePermissionResult: MethodChannel.Result? = null
    private val phonePermissionRequestCode = 2001
    private var pendingCallPermissionResult: MethodChannel.Result? = null
    private val callPermissionRequestCode = 2002
    private var pendingDefaultDialerResult: MethodChannel.Result? = null
    private val defaultDialerRequestCode = 2003
    private var pendingDefaultSmsResult: MethodChannel.Result? = null
    private val defaultSmsRequestCode = 2006
    private var pendingMicPermissionResult: MethodChannel.Result? = null
    private val micPermissionRequestCode = 2004
    private var pendingSpeechResult: MethodChannel.Result? = null
    private val speechRecognitionRequestCode = 3001
    private var pendingSmsPermissionResult: MethodChannel.Result? = null
    private var pendingSmsArguments: Pair<String, String>? = null
    private val smsPermissionRequestCode = 2005

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Ringtone Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ringtoneChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playRingtone" -> {
                        try {
                            stopCurrentRingtone()
                            val uri: Uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                            val r = RingtoneManager.getRingtone(applicationContext, uri)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                r?.isLooping = true
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                                r?.audioAttributes = AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build()
                            } else {
                                @Suppress("DEPRECATION")
                                r?.streamType = AudioManager.STREAM_RING
                            }
                            r?.play()
                            ringtone = r
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("RINGTONE_ERROR", e.message, null)
                        }
                    }
                    "stopRingtone" -> {
                        try {
                            stopCurrentRingtone()
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("RINGTONE_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, smsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isDefaultSmsApp" -> {
                        result.success(Telephony.Sms.getDefaultSmsPackage(this) == packageName)
                    }
                    "requestDefaultSmsApp" -> {
                        try {
                            if (Telephony.Sms.getDefaultSmsPackage(this) == packageName) {
                                result.success(true)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val roleManager =
                                    getSystemService(Context.ROLE_SERVICE) as? android.app.role.RoleManager
                                if (roleManager?.isRoleAvailable(android.app.role.RoleManager.ROLE_SMS) == true) {
                                    pendingDefaultSmsResult = result
                                    startActivityForResult(
                                        roleManager.createRequestRoleIntent(
                                            android.app.role.RoleManager.ROLE_SMS
                                        ),
                                        defaultSmsRequestCode
                                    )
                                } else {
                                    result.success(false)
                                }
                            } else {
                                pendingDefaultSmsResult = result
                                startActivityForResult(
                                    Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT).apply {
                                        putExtra(
                                            Telephony.Sms.Intents.EXTRA_PACKAGE_NAME,
                                            packageName
                                        )
                                    },
                                    defaultSmsRequestCode
                                )
                            }
                        } catch (error: Exception) {
                            pendingDefaultSmsResult = null
                            result.error("SMS_ROLE_ERROR", error.message, null)
                        }
                    }
                    "getSmsMessages" -> {
                        if (Telephony.Sms.getDefaultSmsPackage(this) != packageName) {
                            result.error(
                                "SMS_ROLE_REQUIRED",
                                "Set LeadPilot as the default messaging app to view SMS.",
                                null
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val messages = mutableListOf<Map<String, Any>>()
                            contentResolver.query(
                                Telephony.Sms.CONTENT_URI,
                                arrayOf(
                                    Telephony.Sms._ID,
                                    Telephony.Sms.ADDRESS,
                                    Telephony.Sms.BODY,
                                    Telephony.Sms.DATE,
                                    Telephony.Sms.TYPE,
                                    Telephony.Sms.READ,
                                    Telephony.Sms.THREAD_ID
                                ),
                                null,
                                null,
                                "${Telephony.Sms.DATE} DESC LIMIT 1000"
                            )?.use { cursor ->
                                val idIndex = cursor.getColumnIndexOrThrow(Telephony.Sms._ID)
                                val addressIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
                                val bodyIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.BODY)
                                val dateIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.DATE)
                                val typeIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.TYPE)
                                val readIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.READ)
                                val threadIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.THREAD_ID)
                                while (cursor.moveToNext()) {
                                    messages.add(
                                        mapOf(
                                            "id" to cursor.getLong(idIndex),
                                            "address" to (cursor.getString(addressIndex) ?: ""),
                                            "body" to (cursor.getString(bodyIndex) ?: ""),
                                            "date" to cursor.getLong(dateIndex),
                                            "type" to cursor.getInt(typeIndex),
                                            "read" to (cursor.getInt(readIndex) != 0),
                                            "threadId" to cursor.getLong(threadIndex)
                                        )
                                    )
                                }
                            }
                            result.success(messages)
                        } catch (error: Exception) {
                            result.error("SMS_INBOX_ERROR", error.message, null)
                        }
                    }
                    "markSmsRead" -> {
                        if (Telephony.Sms.getDefaultSmsPackage(this) != packageName) {
                            result.error(
                                "SMS_ROLE_REQUIRED",
                                "Set LeadPilot as the default messaging app to update SMS.",
                                null
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val messageId = call.argument<Number>("id")?.toLong()
                            if (messageId == null) {
                                result.error("INVALID_SMS_ID", "SMS id is required.", null)
                                return@setMethodCallHandler
                            }
                            val values = android.content.ContentValues().apply {
                                put(Telephony.Sms.READ, 1)
                                put(Telephony.Sms.SEEN, 1)
                            }
                            val count = contentResolver.update(
                                Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, messageId.toString()),
                                values,
                                null,
                                null
                            )
                            result.success(count > 0)
                        } catch (error: Exception) {
                            result.error("SMS_READ_ERROR", error.message, null)
                        }
                    }
                    "consumeSmsLaunchRequest" -> {
                        val currentIntent = intent
                        val address = if (
                            currentIntent?.data?.scheme in
                            listOf("sms", "smsto", "mms", "mmsto")
                        ) {
                            currentIntent?.data?.schemeSpecificPart.orEmpty()
                        } else {
                            ""
                        }
                        val openInbox = currentIntent?.getBooleanExtra(
                            "open_sms_inbox",
                            false
                        ) == true
                        val body = currentIntent?.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
                        currentIntent?.removeExtra("open_sms_inbox")
                        currentIntent?.data = null
                        currentIntent?.removeExtra(Intent.EXTRA_TEXT)
                        result.success(
                            mapOf(
                                "openInbox" to openInbox,
                                "address" to address,
                                "body" to body
                            )
                        )
                    }
                    "sendSms" -> {
                        val phone = call.argument<String>("phone")?.trim().orEmpty()
                        val message = call.argument<String>("message")?.trim().orEmpty()
                        if (phone.isEmpty() || message.isEmpty()) {
                            result.error(
                                "INVALID_SMS",
                                "A recipient and message are required.",
                                null
                            )
                            return@setMethodCallHandler
                        }

                        if (ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.SEND_SMS
                            ) == PackageManager.PERMISSION_GRANTED
                        ) {
                            sendSms(phone, message, result)
                        } else if (pendingSmsPermissionResult != null) {
                            result.error(
                                "SMS_PERMISSION_REQUEST_IN_PROGRESS",
                                "An SMS permission request is already in progress.",
                                null
                            )
                        } else {
                            pendingSmsArguments = phone to message
                            pendingSmsPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.SEND_SMS),
                                smsPermissionRequestCode
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Caller ID Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, callerIdChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncCallerIdData" -> {
                        try {
                            val students = call.argument<List<Map<String, Any>>>("students") ?: emptyList()
                            CallerIdCacheManager.saveStudents(applicationContext, students)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SYNC_ERROR", e.message, null)
                        }
                    }
                    "isCallerIdEnabled" -> {
                        result.success(CallerIdCacheManager.isCallerIdEnabled(applicationContext))
                    }
                    "setCallerIdEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        CallerIdCacheManager.setCallerIdEnabled(applicationContext, enabled)
                        result.success(true)
                    }
                    "canDrawOverlays" -> {
                        result.success(Settings.canDrawOverlays(this))
                    }
                    "requestOverlayPermission" -> {
                        try {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OVERLAY_ERROR", e.message, null)
                        }
                    }
                    "hasPhonePermissions" -> {
                        result.success(checkHasPhonePermissions())
                    }
                    "requestPhonePermissions" -> {
                        if (checkHasPhonePermissions()) {
                            result.success(true)
                        } else {
                            val permissions = mutableListOf(Manifest.permission.READ_PHONE_STATE)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                permissions.add(Manifest.permission.READ_CALL_LOG)
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                permissions.add(Manifest.permission.READ_PHONE_NUMBERS)
                            }
                            pendingPhonePermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                permissions.toTypedArray(),
                                phonePermissionRequestCode
                            )
                        }
                    }
                    "getCachedStudentCount" -> {
                        result.success(CallerIdCacheManager.getCachedStudentCount(applicationContext))
                    }
                    "testCallerIdPopup" -> {
                        try {
                            val sampleInfo = StudentCallerInfo(
                                name = "Kamal Perera",
                                phone = "077 123 4567",
                                status = "Interested",
                                location = "Colombo",
                                examType = "2026 A/L",
                                examYear = "",
                                lastComment = "Asked to call back tomorrow afternoon after 4 PM.",
                                streakCount = 3
                            )
                            CallerIdOverlayManager.show(applicationContext, sampleInfo)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("TEST_POPUP_ERROR", e.message, null)
                        }
                    }
                    "dismissOverlay" -> {
                        CallerIdNotificationHelper.cancel(applicationContext)
                        CallerIdActivity.dismissCurrent()
                        CallerIdOverlayManager.dismiss(applicationContext)
                        result.success(true)
                    }
                    "testNotificationBanner" -> {
                        try {
                            val sampleInfo = StudentCallerInfo(
                                name = "Kamal Perera",
                                phone = "077 123 4567",
                                status = "Interested",
                                location = "Colombo",
                                examType = "2026 A/L",
                                examYear = "",
                                lastComment = "Asked to call back tomorrow afternoon after 4 PM.",
                                streakCount = 3
                            )
                            CallerIdNotificationHelper.show(applicationContext, sampleInfo)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("TEST_NOTIFICATION_ERROR", e.message, null)
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val powerManager = getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                        val isIgnoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            powerManager?.isIgnoringBatteryOptimizations(packageName) ?: true
                        } else {
                            true
                        }
                        result.success(isIgnoring)
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            try {
                                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(fallback)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.error("BATTERY_ERROR", e2.message, null)
                            }
                        }
                    }
                    "openAppDetailsSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }
                    "getLatestCallLog" -> {
                        try {
                            val phone = call.argument<String>("phone")
                            val log = getLatestCallLogForPhone(phone)
                            result.success(log)
                        } catch (e: Exception) {
                            result.error("CALL_LOG_ERROR", e.message, null)
                        }
                    }
                    "getPendingCallLogs" -> {
                        try {
                            val list = CallerIdCacheManager.getPendingCallLogs(applicationContext).map { obj ->
                                mapOf(
                                    "phone" to obj.optString("phone"),
                                    "duration" to obj.optLong("duration"),
                                    "type" to obj.optString("type"),
                                    "timestamp" to obj.optLong("timestamp")
                                )
                            }
                            CallerIdCacheManager.clearPendingCallLogs(applicationContext)
                            result.success(list)
                        } catch (e: Exception) {
                            result.error("PENDING_LOGS_ERROR", e.message, null)
                        }
                    }
                    "getSimSlots" -> {
                        try {
                            val slots = mutableListOf<Map<String, Any>>()
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1) {
                                val subscriptionManager = getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as? SubscriptionManager
                                if (subscriptionManager != null &&
                                    ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED) {
                                    val list = subscriptionManager.activeSubscriptionInfoList
                                    if (list != null) {
                                        for (info in list) {
                                            val carrier = info.carrierName?.toString() ?: ""
                                            val display = info.displayName?.toString() ?: "SIM ${info.simSlotIndex + 1}"
                                            slots.add(mapOf(
                                                "slotIndex" to info.simSlotIndex,
                                                "subscriptionId" to info.subscriptionId,
                                                "displayName" to display,
                                                "carrierName" to carrier
                                            ))
                                        }
                                    }
                                }
                            }
                            result.success(slots)
                        } catch (e: Exception) {
                            result.success(emptyList<Map<String, Any>>())
                        }
                    }
                    "getCallingApps" -> {
                        try {
                            val testIntent = Intent(Intent.ACTION_CALL, Uri.parse("tel:12345"))
                            val resolveList = packageManager.queryIntentActivities(testIntent, 0)
                            val apps = mutableListOf<Map<String, Any>>()
                            val telecomManager = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                            val defaultPkg = telecomManager?.defaultDialerPackage ?: ""
                            val seenPackages = mutableSetOf<String>()

                            for (ri in resolveList) {
                                val pkg = ri.activityInfo.packageName
                                if (pkg == packageName || seenPackages.contains(pkg)) continue
                                seenPackages.add(pkg)
                                val appLabel = ri.loadLabel(packageManager).toString()
                                val isDefault = (pkg == defaultPkg)
                                apps.add(mapOf(
                                    "packageName" to pkg,
                                    "appName" to appLabel,
                                    "isDefault" to isDefault
                                ))
                            }
                            result.success(apps)
                        } catch (e: Exception) {
                            result.success(emptyList<Map<String, Any>>())
                        }
                    }
                    "openDefaultAppsSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                val intent = Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                val intent = Intent(Settings.ACTION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }
                    "isDefaultDialer" -> {
                        result.success(LeadPilotCallManager.isDefaultDialer(this))
                    }
                    "requestDefaultDialer" -> {
                        try {
                            if (LeadPilotCallManager.isDefaultDialer(this)) {
                                result.success(true)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val roleManager = getSystemService(Context.ROLE_SERVICE) as? android.app.role.RoleManager
                                if (roleManager != null && roleManager.isRoleAvailable(android.app.role.RoleManager.ROLE_DIALER)) {
                                    pendingDefaultDialerResult = result
                                    val roleIntent = roleManager.createRequestRoleIntent(android.app.role.RoleManager.ROLE_DIALER)
                                    startActivityForResult(roleIntent, defaultDialerRequestCode)
                                } else {
                                    result.success(false)
                                }
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                pendingDefaultDialerResult = result
                                val intent = Intent(TelecomManager.ACTION_CHANGE_DEFAULT_DIALER).apply {
                                    putExtra(TelecomManager.EXTRA_CHANGE_DEFAULT_DIALER_PACKAGE_NAME, packageName)
                                }
                                startActivityForResult(intent, defaultDialerRequestCode)
                            } else {
                                result.success(false)
                            }
                        } catch (e: Exception) {
                            pendingDefaultDialerResult = null
                            result.error("DIALER_ROLE_ERROR", e.message, null)
                        }
                    }
                    "getInitialDialNumber" -> {
                        val number = if (intent?.data?.scheme == "tel") {
                            intent.data?.schemeSpecificPart?.trim() ?: ""
                        } else {
                            ""
                        }
                        if (number.isNotEmpty()) {
                            intent?.data = null
                        }
                        result.success(number)
                    }
                    "hasCallPhonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                    "requestCallPhonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else {
                            val permissions = arrayOf(Manifest.permission.CALL_PHONE)
                            pendingCallPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                permissions,
                                callPermissionRequestCode
                            )
                        }
                    }
                    "directCall" -> {
                        try {
                            val phone = call.argument<String>("phone") ?: ""
                            val simSlot = call.argument<Int>("simSlot") ?: -1
                            val name = call.argument<String>("name") ?: ""

                            if (phone.isBlank()) {
                                result.error("INVALID_PHONE", "Phone number is empty", null)
                                return@setMethodCallHandler
                            }

                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) != PackageManager.PERMISSION_GRANTED) {
                                result.error("PERMISSION_DENIED", "CALL_PHONE permission is not granted", null)
                                return@setMethodCallHandler
                            }

                            val cleanPhone = phone.trim()
                            val callingAppPackage = call.argument<String>("callingAppPackage")
                            val telecomManager = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager

                            var selectedAccount: android.telecom.PhoneAccountHandle? = null
                            if (simSlot >= 0) {
                                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                                    telecomManager == null ||
                                    ContextCompat.checkSelfPermission(
                                        this,
                                        Manifest.permission.READ_PHONE_STATE
                                    ) != PackageManager.PERMISSION_GRANTED
                                ) {
                                    result.error(
                                        "SIM_SELECTION_ERROR",
                                        "Cannot verify the selected SIM. Check phone permissions and try again.",
                                        null
                                    )
                                    return@setMethodCallHandler
                                }

                                val subscriptionManager =
                                    getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE)
                                        as? SubscriptionManager
                                val selectedSubscription = subscriptionManager
                                    ?.activeSubscriptionInfoList
                                    ?.firstOrNull { it.simSlotIndex == simSlot }
                                if (selectedSubscription == null) {
                                    result.error(
                                        "SIM_SELECTION_ERROR",
                                        "SIM ${simSlot + 1} is no longer available. Select an active SIM and try again.",
                                        null
                                    )
                                    return@setMethodCallHandler
                                }

                                val telephonyManager =
                                    getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                                selectedAccount = telecomManager.callCapablePhoneAccounts
                                    .firstOrNull { account ->
                                        val accountSubscriptionId =
                                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                                                telephonyManager != null
                                            ) {
                                                telephonyManager.getSubscriptionId(account)
                                            } else {
                                                account.id.toIntOrNull()
                                                    ?: SubscriptionManager.INVALID_SUBSCRIPTION_ID
                                            }
                                        accountSubscriptionId == selectedSubscription.subscriptionId
                                    }
                                if (selectedAccount == null) {
                                    result.error(
                                        "SIM_SELECTION_ERROR",
                                        "Android could not find a calling account for SIM ${simSlot + 1}.",
                                        null
                                    )
                                    return@setMethodCallHandler
                                }
                            }

                            selectedAccount?.let { account ->
                                telecomManager!!.placeCall(
                                    Uri.fromParts("tel", cleanPhone, null),
                                    android.os.Bundle().apply {
                                        putParcelable(
                                            TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE,
                                            account
                                        )
                                    }
                                )
                                result.success(true)
                                return@setMethodCallHandler
                            }

                            val shouldPlaceDirectly = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                telecomManager != null &&
                                LeadPilotCallManager.isDefaultDialer(this) &&
                                (callingAppPackage.isNullOrEmpty() || callingAppPackage == "auto" || callingAppPackage == packageName)

                            if (shouldPlaceDirectly) {
                                telecomManager!!.placeCall(
                                    Uri.fromParts("tel", cleanPhone, null),
                                    android.os.Bundle()
                                )
                                result.success(true)
                                return@setMethodCallHandler
                            }

                            val intent = Intent(Intent.ACTION_CALL).apply {
                                data = Uri.parse("tel:${Uri.encode(cleanPhone)}")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }

                            if (!callingAppPackage.isNullOrEmpty() && callingAppPackage != "auto" && callingAppPackage != "chooser" && callingAppPackage != packageName) {
                                intent.setPackage(callingAppPackage)
                            } else if (callingAppPackage != "chooser") {
                                val defaultDialer = telecomManager?.defaultDialerPackage
                                if (!defaultDialer.isNullOrEmpty() && defaultDialer != packageName) {
                                    intent.setPackage(defaultDialer)
                                } else {
                                    val resolveList = packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
                                    val systemDialer = resolveList.firstOrNull { ri ->
                                        val p = ri.activityInfo.packageName.lowercase()
                                        p != packageName && (p.contains("dialer") || p.contains("phone") || p.contains("telecom"))
                                    } ?: resolveList.firstOrNull { it.activityInfo.packageName != packageName }
                                    if (systemDialer != null) {
                                        intent.setPackage(systemDialer.activityInfo.packageName)
                                    }
                                }
                            }

                            if (simSlot >= 0) {
                                intent.putExtra("simSlot", simSlot)
                                intent.putExtra("com.android.phone.extra.slot", simSlot)
                                intent.putExtra("slot", simSlot)
                                intent.putExtra("Cdma_SimId", simSlot)
                                if (selectedAccount != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                    intent.putExtra(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, selectedAccount)
                                }
                            }

                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("CALL_ERROR", e.message, null)
                        }
                    }
                    "isAutoRecordEnabled" -> result.success(CallRecorderManager.isAutoRecordEnabled(this))
                    "setAutoRecordEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        CallRecorderManager.setAutoRecordEnabled(this, enabled)
                        result.success(null)
                    }
                    "isAutoSpeakerRecordingEnabled" -> {
                        result.success(CallRecorderManager.isAutoSpeakerRecordingEnabled(this))
                    }
                    "setAutoSpeakerRecordingEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        CallRecorderManager.setAutoSpeakerRecordingEnabled(this, enabled)
                        result.success(null)
                    }
                    "getRecordingStorageLocation" -> {
                        result.success(CallRecorderManager.getRecordingStorageLocation(this))
                    }
                    "setRecordingStorageLocation" -> {
                        val location = call.argument<String>("location") ?: "music"
                        CallRecorderManager.setRecordingStorageLocation(this, location)
                        result.success(null)
                    }
                    "getRecordingStoragePath" -> {
                        result.success(CallRecorderManager.getRecordingsDir(this).absolutePath)
                    }
                    "hasMicrophonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                    "requestMicrophonePermission" -> {
                        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else {
                            pendingMicPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                micPermissionRequestCode
                            )
                        }
                    }
                    "isCallRecordingHelperEnabled" -> {
                        result.success(CallRecordingAccessibilityService.isEnabled(this))
                    }
                    "openCallRecordingHelperSettings" -> {
                        result.success(CallRecordingAccessibilityService.openSettings(this))
                    }
                    "getRecordingAudioSource" -> {
                        result.success(CallRecorderManager.getRecordingAudioSourcePref(this))
                    }
                    "setRecordingAudioSource" -> {
                        val source = call.argument<String>("source") ?: "auto"
                        CallRecorderManager.setRecordingAudioSourcePref(this, source)
                        result.success(null)
                    }
                    "getRecordingDiagnostics" -> {
                        result.success(CallRecorderManager.getDiagnostics(this))
                    }
                    "startRecording" -> {
                        val phone = call.argument<String>("phone") ?: ""
                        result.success(CallRecorderManager.startRecording(this, phone))
                    }
                    "stopRecording" -> result.success(CallRecorderManager.stopRecording(this))
                    "listRecordings" -> result.success(CallRecorderManager.listRecordings(this))
                    "deleteRecording" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(CallRecorderManager.deleteRecording(path))
                    }
                    "playRecording" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(CallRecorderManager.playRecording(path, this))
                    }
                    "stopPlayback" -> { CallRecorderManager.stopPlayback(); result.success(null) }
                    "getPlaybackStatus" -> result.success(CallRecorderManager.getPlaybackStatus())
                    "getCallHistory" -> {
                        try {
                            val list = CallerIdCacheManager.getCallLogs(applicationContext).map { obj ->
                                mapOf(
                                    "phone" to obj.optString("phone"),
                                    "duration" to obj.optLong("duration"),
                                    "type" to obj.optString("type"),
                                    "timestamp" to obj.optLong("timestamp")
                                )
                            }
                            result.success(list)
                        } catch (e: Exception) {
                            result.error("CALL_HISTORY_ERROR", e.message, null)
                        }
                    }
                    "getSystemCallLogs" -> {
                        try {
                            val limit = call.argument<Int>("limit") ?: 50
                            val logs = getSystemCallLogs(limit)
                            result.success(logs)
                        } catch (e: Exception) {
                            result.error("SYSTEM_LOG_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // App Installer Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.call_dial/installer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getApkDownloadPath" -> {
                        try {
                            val dir = File(cacheDir, "updates")
                            if (!dir.exists()) dir.mkdirs()
                            val file = File(dir, "LeadPilot-update.apk")
                            result.success(file.absolutePath)
                        } catch (e: Exception) {
                            result.error("PATH_ERROR", e.message, null)
                        }
                    }
                    "canRequestPackageInstalls" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            result.success(packageManager.canRequestPackageInstalls())
                        } else {
                            result.success(true)
                        }
                    }
                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }
                    "installApk" -> {
                        try {
                            val filePath = call.argument<String>("filePath")
                            if (filePath.isNullOrEmpty()) {
                                result.error("INVALID_PATH", "APK path is empty", null)
                                return@setMethodCallHandler
                            }
                            val file = File(filePath)
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "APK file does not exist", null)
                                return@setMethodCallHandler
                            }

                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                    data = Uri.parse("package:$packageName")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.error("PERMISSION_REQUIRED", "Please allow LeadPilot to install unknown apps.", null)
                                return@setMethodCallHandler
                            }

                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                applicationContext,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Speech Recognition Channel (Native Google Speech Dialog)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, speechChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isRecognitionAvailable" -> {
                        try {
                            val intent = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                            val activities = packageManager.queryIntentActivities(intent, 0)
                            result.success(activities.isNotEmpty())
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "recognizeSpeech" -> {
                        try {
                            val prompt = call.argument<String>("prompt") ?: "Speak your call remark..."
                            val intent = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                putExtra(
                                    android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                    android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                                )
                                putExtra(android.speech.RecognizerIntent.EXTRA_PROMPT, prompt)
                                putExtra(android.speech.RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                            }
                            pendingSpeechResult = result
                            startActivityForResult(intent, speechRecognitionRequestCode)
                        } catch (e: Exception) {
                            pendingSpeechResult = null
                            result.error("SPEECH_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == speechRecognitionRequestCode) {
            if (resultCode == RESULT_OK && data != null) {
                val results = data.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)
                val spokenText = results?.firstOrNull() ?: ""
                pendingSpeechResult?.success(spokenText)
            } else {
                pendingSpeechResult?.success("")
            }
            pendingSpeechResult = null
        } else if (requestCode == defaultDialerRequestCode) {
            pendingDefaultDialerResult?.success(LeadPilotCallManager.isDefaultDialer(this))
            pendingDefaultDialerResult = null
        } else if (requestCode == defaultSmsRequestCode) {
            pendingDefaultSmsResult?.success(
                Telephony.Sms.getDefaultSmsPackage(this) == packageName
            )
            pendingDefaultSmsResult = null
        }
    }

    private fun checkHasPhonePermissions(): Boolean {
        val phoneStateOk = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_PHONE_STATE
        ) == PackageManager.PERMISSION_GRANTED

        val callLogOk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_CALL_LOG
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        return phoneStateOk && callLogOk
    }

    private fun getLatestCallLogForPhone(targetPhone: String?): Map<String, Any>? {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CALL_LOG) != PackageManager.PERMISSION_GRANTED) {
            android.util.Log.w("MainActivity", "READ_CALL_LOG permission not granted when fetching call duration")
            return null
        }
        val cr = contentResolver ?: return null
        val normTarget = CallerIdCacheManager.normalizePhoneNumber(targetPhone)

        val cursor = cr.query(
            CallLog.Calls.CONTENT_URI,
            arrayOf(
                CallLog.Calls.NUMBER,
                CallLog.Calls.DURATION,
                CallLog.Calls.TYPE,
                CallLog.Calls.DATE
            ),
            null,
            null,
            "${CallLog.Calls.DATE} DESC"
        ) ?: return null

        cursor.use { c ->
            val numIdx = c.getColumnIndex(CallLog.Calls.NUMBER)
            val durIdx = c.getColumnIndex(CallLog.Calls.DURATION)
            val typeIdx = c.getColumnIndex(CallLog.Calls.TYPE)
            val dateIdx = c.getColumnIndex(CallLog.Calls.DATE)

            var checkedCount = 0
            while (c.moveToNext() && checkedCount < 10) {
                checkedCount++
                val number = if (numIdx >= 0) c.getString(numIdx) ?: "" else ""
                val duration = if (durIdx >= 0) c.getLong(durIdx) else 0L
                val type = if (typeIdx >= 0) c.getInt(typeIdx) else 0
                val date = if (dateIdx >= 0) c.getLong(dateIdx) else 0L

                val normNum = CallerIdCacheManager.normalizePhoneNumber(number)
                val isMatch = if (normTarget.isNotEmpty() && normNum.isNotEmpty()) {
                    normTarget == normNum || normNum.endsWith(normTarget) || normTarget.endsWith(normNum)
                } else if (normTarget.isEmpty()) {
                    true
                } else {
                    number.filter { it.isDigit() } == targetPhone?.filter { it.isDigit() }
                }

                if (isMatch) {
                    val callTypeStr = when (type) {
                        CallLog.Calls.INCOMING_TYPE -> "incoming"
                        CallLog.Calls.OUTGOING_TYPE -> "outgoing"
                        CallLog.Calls.MISSED_TYPE -> "missed"
                        CallLog.Calls.REJECTED_TYPE -> "rejected"
                        else -> "unknown"
                    }
                    return mapOf(
                        "number" to number,
                        "duration" to duration,
                        "type" to callTypeStr,
                        "timestamp" to date
                    )
                }
            }
        }
        return null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == phonePermissionRequestCode) {
            val granted = checkHasPhonePermissions()
            pendingPhonePermissionResult?.success(granted)
            pendingPhonePermissionResult = null
        } else if (requestCode == callPermissionRequestCode) {
            val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
            pendingCallPermissionResult?.success(granted)
            pendingCallPermissionResult = null
        } else if (requestCode == micPermissionRequestCode) {
            val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            pendingMicPermissionResult?.success(granted)
            pendingMicPermissionResult = null
        } else if (requestCode == smsPermissionRequestCode) {
            val result = pendingSmsPermissionResult
            val sms = pendingSmsArguments
            pendingSmsPermissionResult = null
            pendingSmsArguments = null
            if (result != null && sms != null) {
                if (ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.SEND_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                ) {
                    sendSms(sms.first, sms.second, result)
                } else {
                    result.error(
                        "SMS_PERMISSION_DENIED",
                        "SMS permission was not granted.",
                        null
                    )
                }
            }
        }
    }

    private fun sendSms(phone: String, message: String, result: MethodChannel.Result) {
        try {
            LeadPilotSms.sendAndRecord(this, phone, message)
            result.success(true)
        } catch (error: SecurityException) {
            result.error("SMS_PERMISSION_DENIED", error.message, null)
        } catch (error: Exception) {
            result.error("SMS_SEND_FAILED", error.message, null)
        }
    }

    private fun getSystemCallLogs(limit: Int): List<Map<String, Any>> {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CALL_LOG) != PackageManager.PERMISSION_GRANTED) {
            return emptyList()
        }
        val cr = contentResolver ?: return emptyList()
        val cursor = cr.query(
            CallLog.Calls.CONTENT_URI,
            arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DURATION, CallLog.Calls.TYPE, CallLog.Calls.DATE),
            null,
            null,
            "${CallLog.Calls.DATE} DESC"
        ) ?: return emptyList()
        val result = mutableListOf<Map<String, Any>>()
        cursor.use { c ->
            val numIdx = c.getColumnIndex(CallLog.Calls.NUMBER)
            val durIdx = c.getColumnIndex(CallLog.Calls.DURATION)
            val typeIdx = c.getColumnIndex(CallLog.Calls.TYPE)
            val dateIdx = c.getColumnIndex(CallLog.Calls.DATE)
            while (c.moveToNext() && result.size < limit) {
                val number = if (numIdx >= 0) c.getString(numIdx) ?: "" else ""
                val duration = if (durIdx >= 0) c.getLong(durIdx) else 0L
                val type = if (typeIdx >= 0) c.getInt(typeIdx) else 0
                val date = if (dateIdx >= 0) c.getLong(dateIdx) else 0L
                val callTypeStr = when {
                    type == CallLog.Calls.INCOMING_TYPE -> "incoming"
                    type == CallLog.Calls.OUTGOING_TYPE -> "outgoing"
                    type == CallLog.Calls.MISSED_TYPE -> "missed"
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && type == CallLog.Calls.REJECTED_TYPE -> "rejected"
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && type == CallLog.Calls.BLOCKED_TYPE -> "rejected"
                    type == 3 -> "missed"
                    type == 5 -> "rejected"
                    else -> if (duration > 0L) "incoming" else "outgoing"
                }
                result.add(mapOf("phone" to number, "duration" to duration, "type" to callTypeStr, "timestamp" to date))
            }
        }
        return result
    }

    private fun stopCurrentRingtone() {
        ringtone?.let {
            if (it.isPlaying) it.stop()
        }
        ringtone = null
    }

    override fun onDestroy() {
        stopCurrentRingtone()
        super.onDestroy()
    }
}
