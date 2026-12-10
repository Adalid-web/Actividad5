package com.agrosmart.vision;

/** Shared integer RGB letterbox contract. Input is decoded, oriented RGB pixels.
 * Encoded image decoders and quality screening still require device parity tests. */
public final class PlantPreprocess {
    public static final String CONTRACT="rgb128_bilinear_integer_v2";
    private static final int SIZE=128;
    private PlantPreprocess() {}
    private static int roundedSize(int n,int max) {return Math.max(1,(2*n*SIZE+max)/(2*max));}
    public static byte[] letterbox(int width,int height,int[] rgb) {
        if(width<32||height<32||((long)width)*height>12000000||rgb.length!=width*height)throw new IllegalArgumentException("Image dimensions");
        int max=Math.max(width,height),w=roundedSize(width,max),h=roundedSize(height,max);
        int ox=(SIZE-w)/2,oy=(SIZE-h)/2,dx=2*w,dy=2*h,den=dx*dy;
        byte[] out=new byte[3*SIZE*SIZE];
        for(int y=0;y<h;y++){
            int sy=Math.max(0,Math.min((height-1)*dy,(2*y+1)*height-h));
            int y0=sy/dy,y1=Math.min(y0+1,height-1),fy=sy%dy;
            for(int x=0;x<w;x++){
                int sx=Math.max(0,Math.min((width-1)*dx,(2*x+1)*width-w));
                int x0=sx/dx,x1=Math.min(x0+1,width-1),fx=sx%dx;
                int a=rgb[y0*width+x0],b=rgb[y0*width+x1],c=rgb[y1*width+x0],d=rgb[y1*width+x1];
                for(int ch=0;ch<3;ch++){
                    int shift=(2-ch)*8;
                    int sum=((a>>>shift)&255)*(dx-fx)*(dy-fy)+((b>>>shift)&255)*fx*(dy-fy)+((c>>>shift)&255)*(dx-fx)*fy+((d>>>shift)&255)*fx*fy;
                    out[ch*SIZE*SIZE+(y+oy)*SIZE+x+ox]=(byte)((sum+den/2)/den);
                }
            }
        }
        return out;
    }
}
