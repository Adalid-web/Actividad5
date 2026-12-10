package com.agrosmart.vision;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;

/** Pure CPU quality screening and abstention. Not a disease classifier itself. */
public final class PlantDecision {
    private PlantDecision() {}
    public static String quality(int width,int height,float[] gray) {
        if(width<3||height<3||width>256||height>256||gray.length!=width*height)throw new IllegalArgumentException("invalid pixels");
        double sum=0, squares=0;
        for(float value:gray){if((Float.isNaN(value)||Float.isInfinite(value))||value<0||value>255)throw new IllegalArgumentException("invalid pixel");sum+=value;squares+=value*value;}
        double mean=sum/gray.length,variance=Math.max(0,squares/gray.length-mean*mean);
        if(mean<15||mean>245)return "exposure";
        double lap=0,lap2=0;int n=0;
        for(int y=1;y<height-1;y++)for(int x=1;x<width-1;x++){int i=y*width+x;double v=gray[i-1]+gray[i+1]+gray[i-width]+gray[i+width]-4*gray[i];lap+=v;lap2+=v*v;n++;}
        return variance<25||Math.max(0,lap2/n-(lap/n)*(lap/n))<8?"low_detail":null;
    }
    public static Map<String,Object> decide(float[] logits,List<String> labels,double threshold,double margin,String digest) {
        if(labels.size()<3||labels.size()>64||logits.length!=labels.size()||new HashSet<>(labels).size()!=labels.size()||!labels.contains("unknown")||(Double.isNaN(threshold)||Double.isInfinite(threshold))||threshold<.65||threshold>.95||(Double.isNaN(margin)||Double.isInfinite(margin))||margin<.10||margin>.30||!digest.matches("[a-f0-9]{64}"))throw new IllegalArgumentException("invalid contract");
        double max=-Double.MAX_VALUE;for(float v:logits){if((Float.isNaN(v)||Float.isInfinite(v)))throw new IllegalArgumentException("nonfinite logit");max=Math.max(max,v);}
        double sum=0;double[] p=new double[logits.length];for(int i=0;i<p.length;i++){if(!labels.get(i).matches("[a-z][a-z0-9_]{1,63}"))throw new IllegalArgumentException("invalid label");sum+=(p[i]=Math.exp(logits[i]-max));}
        int first=0,second=-1;for(int i=1;i<p.length;i++){if(p[i]>p[first]){second=first;first=i;}else if(second<0||p[i]>p[second])second=i;}
        double score=p[first]/sum,gap=(p[first]-p[second])/sum;
        boolean accepted=!labels.get(first).equals("unknown")&&score>=threshold&&gap>=margin;
        return result(accepted?"hypothesis":"uncertain",accepted?labels.get(first):null,accepted?score:null,null,digest);
    }
    public static Map<String,Object> result(String status,String label,Double score,String reason,String digest){
        Map<String,Object> r=new HashMap<>();r.put("status",status);r.put("label",label);r.put("score",score);r.put("reason",reason);r.put("modelSha256",digest);r.put("notice","Orientación, no diagnóstico definitivo. Puntuación no calibrada.");return r;
    }
}
