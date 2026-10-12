import java.util.concurrent.locks.StampedLock;
import org.teavm.classlib.java.util.concurrent.locks.TStampedLock;

/** Same scenarios for the fixed JDK lock and experimental monitor implementation. */
public final class ProofStampedLockMain {
    interface Lock {
        long read(); long write(); long tryRead(); long tryWrite(); long optimistic();
        boolean valid(long stamp); boolean reading(); boolean writing(); int readers();
        void unread(long stamp); void unwrite(long stamp);
    }
    static Lock create(boolean original) {
        if (original) {
            StampedLock lock = new StampedLock();
            return new Lock() {
                public long read(){return lock.readLock();} public long write(){return lock.writeLock();}
                public long tryRead(){return lock.tryReadLock();} public long tryWrite(){return lock.tryWriteLock();}
                public long optimistic(){return lock.tryOptimisticRead();} public boolean valid(long s){return lock.validate(s);}
                public boolean reading(){return lock.isReadLocked();} public boolean writing(){return lock.isWriteLocked();}
                public int readers(){return lock.getReadLockCount();}
                public void unread(long s){lock.unlockRead(s);} public void unwrite(long s){lock.unlockWrite(s);}
            };
        }
        TStampedLock lock = new TStampedLock();
        return new Lock() {
            public long read(){return lock.readLock();} public long write(){return lock.writeLock();}
            public long tryRead(){return lock.tryReadLock();} public long tryWrite(){return lock.tryWriteLock();}
            public long optimistic(){return lock.tryOptimisticRead();} public boolean valid(long s){return lock.validate(s);}
            public boolean reading(){return lock.isReadLocked();} public boolean writing(){return lock.isWriteLocked();}
            public int readers(){return lock.getReadLockCount();}
            public void unread(long s){lock.unlockRead(s);} public void unwrite(long s){lock.unlockWrite(s);}
        };
    }
    static int checks;
    static void check(boolean value) { if(!value)throw new AssertionError("Stamped lock mismatch");checks++; }
    static void wrongUnlock(Runnable task) {
        try {task.run();throw new AssertionError("Invalid stamp accepted");}catch(IllegalMonitorStateException expected){checks++;}
    }
    static void sleep(long millis) {
        try {Thread.sleep(millis);}catch(InterruptedException e){throw new AssertionError("Unexpected test interruption");}
    }
    static void join(Thread t) throws Exception {t.join(10000);check(!t.isAlive());}
    static void stateTests(Lock lock) {
        check(!lock.reading()&&!lock.writing()&&lock.readers()==0);
        long optimistic=lock.optimistic();check(optimistic!=0&&lock.valid(optimistic)&&!lock.valid(0));
        long[] readers=new long[260];
        for(int i=0;i<readers.length;i++){readers[i]=lock.read();check(readers[i]!=0&&lock.readers()==i+1);}
        check(lock.reading()&&!lock.writing()&&lock.tryWrite()==0&&lock.valid(optimistic));
        wrongUnlock(()->lock.unwrite(readers[0]));wrongUnlock(()->lock.unread(0));wrongUnlock(()->lock.unread(optimistic));
        for(int i=readers.length-1;i>=0;i--){lock.unread(readers[i]);check(lock.readers()==i);}
        wrongUnlock(()->lock.unread(readers[0]));
        long write=lock.write();check(lock.writing()&&!lock.reading()&&lock.optimistic()==0&&lock.tryRead()==0&&lock.tryWrite()==0);
        check(!lock.valid(optimistic));wrongUnlock(()->lock.unwrite(write+256));wrongUnlock(()->lock.unread(write));
        lock.unwrite(write);check(!lock.writing()&&!lock.valid(write)&&!lock.valid(optimistic));
        wrongUnlock(()->lock.unwrite(write));
        long r=lock.tryRead();check(r!=0);lock.unread(r);long w=lock.tryWrite();check(w!=0);lock.unwrite(w);
        // Stamps are versions, not per-thread ownership tokens. Original accepts same-version read stamps.
        long a=lock.read(),b=lock.read();lock.unread(a);lock.unread(a);check(lock.readers()==0);
        wrongUnlock(()->lock.unread(b));
        Thread.currentThread().interrupt();r=lock.read();check(Thread.currentThread().isInterrupted());lock.unread(r);Thread.interrupted();
    }
    static final class Shared {volatile int entered;volatile boolean go;volatile int inside;int value;volatile Throwable error;}
    static void waitFor(Shared s,int target) {
        long end=System.currentTimeMillis()+8000;
        while(s.entered<target){if(System.currentTimeMillis()>end)throw new AssertionError("Thread did not enter");sleep(1);}
    }
    static void healthy(Shared s) {
        if(s.error!=null)throw new AssertionError("Worker exception="+s.error.getClass().getName()+"; message="+s.error.getMessage());
    }
    static void contentionTests(Lock lock) throws Exception {
        Shared s=new Shared();long held=lock.write();
        Thread reader=new Thread(()->{try{s.entered=1;long r=lock.read();s.go=true;lock.unread(r);}catch(Throwable e){s.error=e;}});
        reader.start();waitFor(s,1);sleep(10);check(!s.go);lock.unwrite(held);join(reader);check(s.go&&s.error==null);
        // Distinct threads can hold read locks simultaneously.
        s.entered=0;s.go=false;
        Thread firstReader=new Thread(()->{try{long r=lock.read();s.entered=1;while(!s.go)sleep(1);lock.unread(r);}catch(Throwable e){s.error=e;}});
        Thread secondReader=new Thread(()->{try{long r=lock.read();if(lock.readers()!=2)throw new AssertionError("Readers did not share lock");s.go=true;lock.unread(r);}catch(Throwable e){s.error=e;}});
        firstReader.start();waitFor(s,1);secondReader.start();join(secondReader);join(firstReader);healthy(s);check(s.go&&lock.readers()==0);
        // A writer waits for both readers, including after only one has been released.
        long a=lock.read(),b=lock.read();s.entered=0;s.go=false;
        Thread writer=new Thread(()->{try{s.entered=1;long w=lock.write();s.go=true;lock.unwrite(w);}catch(Throwable e){s.error=e;}});
        writer.start();waitFor(s,1);sleep(10);check(!s.go);lock.unread(a);sleep(10);check(!s.go);lock.unread(b);join(writer);check(s.go&&s.error==null);
        // Uninterruptible acquisition must continue waiting and restore the interrupt flag.
        held=lock.write();s.entered=0;s.go=false;
        Thread interrupted=new Thread(()->{try{s.entered=1;long r=lock.read();s.go=Thread.currentThread().isInterrupted();lock.unread(r);}catch(Throwable e){s.error=e;}});
        interrupted.start();waitFor(s,1);sleep(10);interrupted.interrupt();sleep(10);check(!s.go);lock.unwrite(held);join(interrupted);healthy(s);check(s.go&&s.error==null);
        a=lock.read();s.entered=0;s.go=false;
        Thread interruptedWriter=new Thread(()->{try{s.entered=1;long w=lock.write();s.go=Thread.currentThread().isInterrupted();lock.unwrite(w);}catch(Throwable e){s.error=e;}});
        interruptedWriter.start();waitFor(s,1);sleep(10);interruptedWriter.interrupt();sleep(10);check(!s.go);lock.unread(a);join(interruptedWriter);healthy(s);check(s.go&&s.error==null);
        // StampedLock permits one thread to release a write lock acquired by another.
        final long foreign=lock.write();Thread release=new Thread(()->{try{lock.unwrite(foreign);}catch(Throwable e){s.error=e;}});release.start();join(release);check(!lock.writing()&&s.error==null);
        Thread[] workers=new Thread[7];
        for(int i=0;i<workers.length;i++){
            final boolean writes=i<3;
            workers[i]=new Thread(()->{try{
                for(int j=0;j<60;j++){
                    long stamp=writes?lock.write():lock.read();
                    if(writes){if(s.inside!=0)throw new AssertionError("Writers overlapped");s.inside++;int value=s.value;sleep(1);s.value=value+1;s.inside--;}
                    else {if(s.inside!=0)throw new AssertionError("Read overlapped write");int value=s.value;sleep(1);if(value!=s.value)throw new AssertionError("Protected value changed");}
                    if(writes)lock.unwrite(stamp);else lock.unread(stamp);
                }
            }catch(Throwable e){s.error=e;}});workers[i].start();
        }
        for(Thread t:workers)join(t);check(s.error==null&&s.value==180&&!lock.reading()&&!lock.writing());
    }
    public static void main(String[] args) throws Exception {
        boolean original=args.length>0&&args[0].equals("jdk");
        try {
            Lock lock=create(original);stateTests(lock);contentionTests(lock);
            if(args.length>0&&args[0].equals("wrong"))check(false);
            System.out.println("PASS stamped lock state, overflow, contention and interruption checks="+checks+"; writes=180");
        } catch(Throwable e) {
            System.out.println("FAILED check="+checks+"; exception="+e.getClass().getName()+"; message="+e.getMessage());
            throw e;
        }
    }
}
