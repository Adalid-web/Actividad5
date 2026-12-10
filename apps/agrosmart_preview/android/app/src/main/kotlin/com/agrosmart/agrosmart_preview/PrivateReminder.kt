package com.agrosmart.agrosmart_preview

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import com.agrosmart.vision.ReminderTiming

// Eight installation-wide generic slots; only UTC time, interval and expiry. No account identifiers, coordinates,
// titles, descriptions, crop names or account information cross this channel.
object PrivateReminder {
    const val REQUEST = 7612
    private const val ID = 7613
    private const val CHANNEL = "agrosmart.private.review.qa.v1"
    private const val ACTION = "com.agrosmart.private.REVIEW_QA"
    fun allowed(c: Context): Boolean = c.packageName in setOf("com.agrosmart.libraryqa", "com.agrosmart.inventoryqa", "com.agrosmart.modelqa") && (c.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
    fun permission(c: Context): Boolean = allowed(c) && (Build.VERSION.SDK_INT < 33 || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) && (Build.VERSION.SDK_INT < 24 || (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled())
    private const val SLOTS = 8
    private fun prefs(c:Context)=c.getSharedPreferences("private_generic_reminders_v2",Context.MODE_PRIVATE)
    private fun intent(c: Context, slot:Int, due:Long): PendingIntent = PendingIntent.getBroadcast(c, ID+slot, Intent(c, PrivateReminderReceiver::class.java).setAction(ACTION).putExtra("slot",slot).putExtra("due",due), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    private fun validSlot(slot:Int)=slot in 0 until SLOTS
    private fun alarm(c:Context)=c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    private fun notification(c:Context)=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private fun arm(c:Context,slot:Int,due:Long){alarm(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,due,intent(c,slot,due))}
    private fun saved(c:Context,slot:Int)=prefs(c).getLong("due$slot",0L)
    private fun clear(c:Context,slot:Int){
        check(prefs(c).edit().remove("due$slot").remove("interval$slot").remove("expiry$slot").commit())
        alarm(c).cancel(intent(c,slot,0));notification(c).cancel(ID+slot)
    }
    @Synchronized fun cancel(c: Context, slot:Int=0) {check(allowed(c)&&validSlot(slot));clear(c,slot)}
    @Synchronized fun cancelAll(c:Context){check(allowed(c));for(slot in 0 until SLOTS)clear(c,slot)}
    @Synchronized fun schedule(c: Context, millis: Long,slot:Int=0,days:Int=0): Boolean {
        check(permission(c));val now=System.currentTimeMillis();require(validSlot(slot)&&ReminderTiming.valid(now,millis,days))
        // Deduplicate exact UTC times in different slots; explicit replacement only.
        if((0 until SLOTS).any{it!=slot&&saved(c,it)==millis})return false
        val nm=notification(c)
        if(Build.VERSION.SDK_INT>=26){nm.createNotificationChannel(NotificationChannel(CHANNEL,"Recordatorios privados",NotificationManager.IMPORTANCE_DEFAULT).apply{lockscreenVisibility=Notification.VISIBILITY_SECRET});if(nm.getNotificationChannel(CHANNEL)?.importance==NotificationManager.IMPORTANCE_NONE)return false}
        val expiry=if(days==0)millis+ReminderTiming.DAY else now+30*ReminderTiming.DAY
        check(prefs(c).edit().putLong("due$slot",millis).putInt("interval$slot",days).putLong("expiry$slot",expiry).commit())
        try{arm(c,slot,millis)}catch(e:Exception){clear(c,slot);throw e};return true
    }
    @Synchronized fun recover(c:Context){
        if(!allowed(c))return
        if(!permission(c)){cancelAll(c);return}
        val now=System.currentTimeMillis()
        for(slot in 0 until SLOTS){val due=saved(c,slot);if(due==0L)continue
            val p=prefs(c);val next=ReminderTiming.next(due,p.getInt("interval$slot",0),p.getLong("expiry$slot",0),now)
            if(next==0L)clear(c,slot) else {check(p.edit().putLong("due$slot",next).commit());arm(c,slot,next)}
        }
    }
    @Synchronized fun deliver(c: Context, intent: Intent) {
        if(intent.action==Intent.ACTION_BOOT_COMPLETED){recover(c);return}
        if(intent.action!=ACTION||!allowed(c))return
        if(!permission(c)){cancelAll(c);return}
        val slot=intent.getIntExtra("slot",-1);if(!validSlot(slot))return
        val due=saved(c,slot);if(due==0L||intent.getLongExtra("due",0)!=due)return
        val now=System.currentTimeMillis();val p=prefs(c);val expiry=p.getLong("expiry$slot",0)
        if(now<due){arm(c,slot,due);return}
        if(now>expiry){clear(c,slot);return}
        val next=ReminderTiming.next(due,p.getInt("interval$slot",0),expiry,now)
        // Consume durable occurrence first: duplicate broadcasts cannot notify twice.
        // A process interruption between commit and notify may miss an occurrence.
        if(next==0L)clear(c,slot) else {check(p.edit().putLong("due$slot",next).commit());arm(c,slot,next)}
        val open=PendingIntent.getActivity(c,ID+slot,Intent(c,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,CHANNEL) else Notification.Builder(c)
        notification(c).notify(ID+slot,builder.setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle("AgroSmart AI").setContentText("Abre la aplicación para revisar tus alertas.").setVisibility(Notification.VISIBILITY_SECRET).setAutoCancel(true).setContentIntent(open).build())
    }
}
class PrivateReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) { try { PrivateReminder.deliver(context, intent) } catch (_: Exception) { /* No private diagnostic output. */ } }
}
