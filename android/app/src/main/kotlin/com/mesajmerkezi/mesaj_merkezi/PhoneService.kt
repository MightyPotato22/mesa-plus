@file:Suppress("DEPRECATION")
package com.mesajmerkezi.mesaj_merkezi

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.*
import android.telecom.*
import android.text.InputType
import android.view.*
import android.widget.*
import androidx.core.app.NotificationCompat

internal fun Context.allowed(permission: String) =
    checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

internal val Context.telecom get() = getSystemService(TelecomManager::class.java)!!
internal val Context.isDialer get() = telecom.defaultDialerPackage == packageName
internal fun PhoneAccountHandle.token() = fingerprint(componentName.flattenToString(), id, userHandle.toString())
internal fun Context.accounts() = if (allowed(Manifest.permission.READ_PHONE_STATE))
    telecom.callCapablePhoneAccounts.filter { telecom.getPhoneAccount(it)?.supportsUriScheme("tel") == true }
    else emptyList()

internal fun Context.dial(raw: String, account: String? = null) {
    val number = requireNotNull(phoneNumber(raw))
    val uri = Uri.fromParts("tel", number, null)
    if (!isDialer) {
        require(account == null)
        val pkg = requireNotNull(telecom.defaultDialerPackage)
        startActivity(Intent(Intent.ACTION_DIAL, uri).setPackage(pkg))
        return
    }
    check(allowed(Manifest.permission.CALL_PHONE))
    val extras = Bundle()
    if (account != null && !android.telephony.PhoneNumberUtils.isEmergencyNumber(number)) {
        extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE,
            accounts().single { it.token() == account })
    }
    telecom.placeCall(uri, extras)
}

private fun Activity.layout(): LinearLayout {
    window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
    val d = resources.displayMetrics.density
    val column = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        val edge = (20 * d).toInt()
        setPadding(edge, edge, edge, edge)
    }
    setContentView(ScrollView(this).apply {
        setBackgroundColor(Color.BLACK)
        addView(column)
        setOnApplyWindowInsetsListener { _, i ->
            setPadding(i.systemWindowInsetLeft, i.systemWindowInsetTop, i.systemWindowInsetRight, i.systemWindowInsetBottom)
            i
        }
    })
    return column
}

private fun LinearLayout.label(value: String) = addView(TextView(context).apply {
    text = value
    textSize = 23f
    gravity = Gravity.CENTER
    setPadding(0, 30, 0, 30)
})

private fun LinearLayout.action(value: String, block: () -> Unit) {
    addView(Button(context).apply {
        text = value
        isAllCaps = false
        setOnClickListener {
            runCatching { block() }.onFailure {
                Toast.makeText(context, "Action unavailable. Check phone permissions.", Toast.LENGTH_SHORT).show()
            }
        }
    }, LinearLayout.LayoutParams(if (orientation == LinearLayout.HORIZONTAL) 0 else -1, -2, 1f))
}

/** Dışarıdan gelen tel: adresi yalnızca önceden doldurur. */
class DialActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val column = layout()
        column.label("OneChat")
        val field = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_PHONE
            hint = "Phone number"
            textSize = 27f
            gravity = Gravity.CENTER
            setText(phoneNumber(intent.data?.takeIf { it.scheme == "tel" }?.schemeSpecificPart).orEmpty())
        }
        column.addView(field, -1, -2)
        for (row in listOf("123","456","789","+0⌫")) {
            val buttons = LinearLayout(this)
            column.addView(buttons, -1, -2)
            for (key in row) buttons.action("$key") {
                if (key == '⌫') field.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL))
                else field.text.insert(field.selectionStart.coerceAtLeast(0), "$key")
            }
        }
        column.action("Call") {
            if (isDialer && !allowed(Manifest.permission.CALL_PHONE)) {
                requestPermissions(arrayOf(Manifest.permission.CALL_PHONE), 1)
            } else {
                dial(field.text.toString())
                finish()
            }
        }
        column.action("SMS / MMS") {
            val number = requireNotNull(phoneNumber(field.text.toString()))
            val pkg = requireNotNull(android.provider.Telephony.Sms.getDefaultSmsPackage(this))
            startActivity(Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", number, null)).setPackage(pkg))
        }
        column.action("Cancel") { finish() }
    }
}

class PhoneService : InCallService() {
    companion object {
        internal var active: PhoneService? = null
        internal var refresh: (() -> Unit)? = null
        private const val ID = 71956
        private const val CHANNEL = "onechat.calls"
    }
    internal val tracked = linkedSetOf<Call>()
    private val callbacks = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) = update()
        override fun onDetailsChanged(call: Call, details: Call.Details) = update()
    }
    override fun onCallAdded(call: Call) {
        active = this
        tracked.add(call)
        call.registerCallback(callbacks)
        update()
        if (call.state != Call.STATE_RINGING) runCatching { startActivity(screen()) }
    }
    override fun onCallRemoved(call: Call) {
        call.unregisterCallback(callbacks)
        tracked.remove(call)
        update()
    }
    override fun onCallAudioStateChanged(audioState: CallAudioState) { refresh?.invoke() }
    override fun onDestroy() {
        tracked.forEach { it.unregisterCallback(callbacks) }
        tracked.clear()
        if (active === this) update()
        super.onDestroy()
    }
    private fun screen() = Intent(this, OngoingCallActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    private fun update() {
        val manager = getSystemService(NotificationManager::class.java)!!
        val call = tracked.firstOrNull { it.state == Call.STATE_RINGING } ?: tracked.firstOrNull()
        if (call == null) {
            active = null
            manager.cancel(ID)
            refresh?.invoke()
            return
        }
        refresh?.invoke()
        val ringing = call.state == Call.STATE_RINGING
        val posted = runCatching {
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "Calls", NotificationManager.IMPORTANCE_HIGH)
                    .apply { setSound(null, null) })
            }
            val open = PendingIntent.getActivity(this, 0, screen(), PendingIntent.FLAG_IMMUTABLE)
            val note = NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.sym_action_call)
                .setContentTitle(if (ringing) "Incoming call" else "Call in progress")
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setContentText("Tap for call controls")
                .setCategory(NotificationCompat.CATEGORY_CALL)
                .setOngoing(true).setOnlyAlertOnce(false)
                .setPriority(NotificationCompat.PRIORITY_MAX).setContentIntent(open)
            if (ringing) note.setFullScreenIntent(open, true)
            manager.notify(ID, note.build())
            manager.areNotificationsEnabled() && (Build.VERSION.SDK_INT < 26 ||
                manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
        }.getOrDefault(false)
        if (!posted && ringing) runCatching { startActivity(screen()) }
    }
}

class OngoingCallActivity : Activity() {
    private lateinit var column: LinearLayout
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        column = layout()
    }
    private val redraw: () -> Unit = { render() }
    override fun onStart() {
        super.onStart()
        PhoneService.refresh = redraw
        render()
    }
    override fun onStop() {
        if (PhoneService.refresh === redraw) PhoneService.refresh = null
        super.onStop()
    }

    private fun render() {
        val phone = PhoneService.active ?: return finish()
        column.removeAllViews()
        for (call in phone.tracked.sortedBy { it.state != Call.STATE_RINGING }) with(column) {
            val details = call.details
            val number = if (details.handlePresentation == TelecomManager.PRESENTATION_ALLOWED)
                phoneNumber(details.handle?.schemeSpecificPart) else null
            val state = call.state
            label(number ?: "Private caller")
            when (state) {
                Call.STATE_RINGING -> {
                    action("Answer") { call.answer(VideoProfile.STATE_AUDIO_ONLY) }
                    action("Decline") { call.reject(false, null) }
                }
                Call.STATE_SELECT_PHONE_ACCOUNT -> {
                    val options = details.intentExtras?.getParcelableArrayList<PhoneAccountHandle>(
                        Call.AVAILABLE_PHONE_ACCOUNTS)
                    options?.forEach { h ->
                        action(telecom.getPhoneAccount(h)?.label?.toString() ?: "SIM") {
                            call.phoneAccountSelected(h, false)
                        }
                    }
                    action("Cancel") { call.disconnect() }
                }
                Call.STATE_DISCONNECTED, Call.STATE_DISCONNECTING -> label("Call ended")
                else -> {
                    val held = state == Call.STATE_HOLDING
                    label(if (held) "On hold" else if (state == Call.STATE_ACTIVE) "Connected" else "Calling…")
                    action("End call") { call.disconnect() }
                    if (details.can(Call.Details.CAPABILITY_HOLD)) action(if (held) "Resume" else "Hold") {
                        if (held) call.unhold() else call.hold()
                    }
                    if (state == Call.STATE_ACTIVE) {
                        val audio = phone.callAudioState
                        if (audio != null) {
                            action(if (audio.isMuted) "Unmute" else "Mute") { phone.setMuted(!audio.isMuted) }
                            for ((route, name) in listOf(1 to "Earpiece", 2 to "Bluetooth", 4 to "Wired headset", 8 to "Speaker")) {
                                if (audio.supportedRouteMask and route != 0) {
                                    action(if (audio.route == route) "✓ $name" else name) { phone.setAudioRoute(route) }
                                }
                            }
                        }
                        for (row in listOf("123", "456", "789", "*0#")) {
                            val keys = LinearLayout(context)
                            addView(keys, -1, -2)
                            row.forEach { key -> keys.action("$key") {
                                call.playDtmfTone(key)
                                postDelayed({ call.stopDtmfTone() }, 150)
                            } }
                        }
                    }
                }
            }
        }
    }
}
