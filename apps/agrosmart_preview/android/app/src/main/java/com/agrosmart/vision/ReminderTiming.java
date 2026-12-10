package com.agrosmart.vision;
/** UTC interval arithmetic, no account data. Missed recurring alarms are skipped. */
public final class ReminderTiming {
    public static final long DAY=86400000L;
    public static boolean valid(long now,long due,int days){return now>0&&due>now&&due-now>=60000L&&due-now<=7*DAY&&(days==0||days==1||days==7);}
    public static long next(long due,int days,long expiry,long now){
        if(due<=0||expiry<due||now<=0||now>expiry||!(days==0||days==1||days==7))return 0;
        if(due>now)return due;
        if(days==0)return 0;
        long interval=days*DAY, steps=(now-due)/interval+1;
        if(steps>(expiry-due)/interval)return 0;
        return due+steps*interval;
    }
}
