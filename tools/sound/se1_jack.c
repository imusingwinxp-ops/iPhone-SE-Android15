// se1-jack: the headphone jack, for a shell script.
//   se1-jack volume <dB below full, 0-50>   sets the headphone amplifier
//   se1-jack wait <0|1>                     prints 0 or 1 once the state is not the given one any more
#include <sys/ioctl.h>
#include <sound/asound.h>
#include <asm/unistd.h>
static long sc(long n,long a,long b,long c,long d){register long x8 asm("x8")=n,x0 asm("x0")=a,x1 asm("x1")=b,x2 asm("x2")=c,x3 asm("x3")=d;
 asm volatile("svc 0":"+r"(x0):"r"(x8),"r"(x1),"r"(x2),"r"(x3):"memory","cc");return x0;}
static void say(const char*s){long n=0;while(s[n])n++;sc(__NR_write,1,(long)s,n,0);}
static void pn(const char*s,long v){char b[24];int i=23,g=v<0;if(g)v=-v;b[i]=0;do{b[--i]='0'+v%10;v/=10;}while(v);if(g)b[--i]='-';say(s);say(b+i);say("\n");}
static long num(const char*s){long v=0;while(*s>='0'&&*s<='9')v=v*10+*s++-'0';return v;}
void*memset(void*p,int c,unsigned long n){volatile char*q=p;while(n--)*q++=c;return p;}
static struct snd_ctl_elem_value v; static struct snd_ctl_elem_info in; static struct snd_ctl_event ev[8];
static void pick(int iface,const char*n){memset(&v,0,sizeof v);memset(&in,0,sizeof in);v.id.iface=in.id.iface=iface;for(int k=0;n[k];k++)v.id.name[k]=in.id.name[k]=n[k];}
__attribute__((used)) void run(long*sp){ char**a=(char**)(sp+1); if(sp[0]<3){say("usage\n");sc(__NR_exit,2,0,0,0);}
 long fd=sc(__NR_openat,-100,(long)"/dev/snd/controlC1",2,0); if(fd<0){pn("no headphone card: ",fd);sc(__NR_exit,3,0,0,0);}
 long want=num(a[2]),r;
 if(a[1][0]=='v'){ pick(SNDRV_CTL_ELEM_IFACE_MIXER,"Headphone Playback Volume"); r=sc(__NR_ioctl,fd,SNDRV_CTL_IOCTL_ELEM_INFO,(long)&in,0); if(r<0){pn("no volume control: ",r);sc(__NR_exit,4,0,0,0);}
  long t=in.value.integer.max-want; if(t<in.value.integer.min)t=in.value.integer.min; v.value.integer.value[0]=t; r=sc(__NR_ioctl,fd,SNDRV_CTL_IOCTL_ELEM_WRITE,(long)&v,0); pn(r<0?"volume not set: ":"headphone amplifier step: ",r<0?r:t); sc(__NR_exit,r<0?5:0,0,0,0);}
 int on=1; sc(__NR_ioctl,fd,SNDRV_CTL_IOCTL_SUBSCRIBE_EVENTS,(long)&on,0);   // before the first look, so nothing is missed
 for(;;){ pick(SNDRV_CTL_ELEM_IFACE_CARD,"Headphone Jack"); r=sc(__NR_ioctl,fd,SNDRV_CTL_IOCTL_ELEM_READ,(long)&v,0); if(r<0){pn("no jack control: ",r);sc(__NR_exit,6,0,0,0);}
  long s=!!v.value.integer.value[0]; if(s!=want){say(s?"1\n":"0\n");sc(__NR_exit,0,0,0,0);}
  r=sc(__NR_read,fd,(long)ev,sizeof ev,0); if(r<0&&r!=-4){pn("read: ",r);sc(__NR_exit,7,0,0,0);} } }
asm(".globl _start\n_start: mov x0,sp\n bl run\n");
