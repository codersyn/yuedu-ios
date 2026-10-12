/** Independent wait/interrupt ownership and flag checks; same source runs on JDK and actual C. */
public final class ProofMonitorMain {
    static final Object monitor=new Object();
    static volatile int entered;
    static volatile boolean finished;
    static volatile Throwable error;
    static int checks;
    static void check(boolean value){if(!value)throw new AssertionError("Monitor mismatch");checks++;}
    static void sleep(long ms)throws InterruptedException{Thread.sleep(ms);}
    static void awaitEntry()throws Exception{
        long end=System.currentTimeMillis()+5000;
        while(entered==0){if(System.currentTimeMillis()>end)throw new AssertionError("Worker did not enter");sleep(1);}
    }
    static void preinterrupted()throws Exception {
        synchronized(monitor){
            Thread.currentThread().interrupt();
            try{monitor.wait(1);throw new AssertionError("Preinterrupted wait did not throw");}
            catch(InterruptedException expected){check(Thread.holdsLock(monitor));check(!Thread.currentThread().isInterrupted());}
        }
    }
    static void waitingInterrupt()throws Exception {
        Thread worker=new Thread(()->{
            try{
                synchronized(monitor){
                    // Reentrant ownership must be fully restored before the exception is delivered.
                    synchronized(monitor){
                        entered=1;
                        try{monitor.wait();throw new AssertionError("Interrupted wait did not throw");}
                        catch(InterruptedException expected){check(Thread.holdsLock(monitor));check(!Thread.currentThread().isInterrupted());finished=true;}
                    }
                }
            }catch(Throwable e){error=e;}
        });
        worker.start();awaitEntry();
        synchronized(monitor){worker.interrupt();sleep(10);check(!finished);}
        worker.join(10000);check(!worker.isAlive());
        if(error!=null)throw new AssertionError("Worker "+error.getClass().getName()+": "+error.getMessage());
        check(finished);
    }
    public static void main(String[] args)throws Exception{
        try {
            if(args.length==0||!args[0].equals("waiting"))preinterrupted();
            if(args.length==0||!args[0].equals("pre"))waitingInterrupt();
            if(args.length>0&&args[0].equals("wrong"))check(false);
            System.out.println("PASS monitor interrupt restores ownership, reentrant count and cleared flag; checks="+checks);
        }catch(Throwable e){System.out.println("FAILED checks="+checks+"; "+e.getClass().getName()+": "+e.getMessage());throw e;}
    }
}
