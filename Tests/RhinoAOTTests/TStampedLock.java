package org.teavm.classlib.java.util.concurrent.locks;

/** Evaluation only: the internal Rhino lock methods, implemented with real monitors and stamps. */
public final class TStampedLock {
    private static final long READ_BITS = 127L;
    private static final long WRITE_BIT = 128L;
    private static final long VERSION_BITS = ~READ_BITS;
    private static final long ORIGIN = 256L;
    private long state = ORIGIN;
    private int readers;

    private long acquireRead() {
        if (readers == Integer.MAX_VALUE) throw new IllegalStateException("Reader capacity");
        readers++;
        state = (state & VERSION_BITS) | Math.min(readers, 126);
        return state;
    }

    public synchronized long tryReadLock() {
        return (state & WRITE_BIT) == 0 ? acquireRead() : 0L;
    }

    public synchronized long tryWriteLock() {
        if ((state & (READ_BITS | WRITE_BIT)) != 0) return 0L;
        state |= WRITE_BIT;
        return state;
    }

    public synchronized long readLock() {
        boolean interrupted = false;
        while ((state & WRITE_BIT) != 0) {
            try { wait(); } catch (InterruptedException e) { interrupted = true; }
        }
        long stamp = acquireRead();
        if (interrupted) Thread.currentThread().interrupt();
        return stamp;
    }

    public synchronized long writeLock() {
        boolean interrupted = false;
        while ((state & (READ_BITS | WRITE_BIT)) != 0) {
            try { wait(); } catch (InterruptedException e) { interrupted = true; }
        }
        state |= WRITE_BIT;
        if (interrupted) Thread.currentThread().interrupt();
        return state;
    }

    public synchronized long tryOptimisticRead() {
        return (state & WRITE_BIT) == 0 ? state & VERSION_BITS : 0L;
    }

    public synchronized boolean validate(long stamp) {
        return (stamp & VERSION_BITS) == (state & VERSION_BITS);
    }

    public synchronized boolean isReadLocked() { return readers != 0; }
    public synchronized boolean isWriteLocked() { return (state & WRITE_BIT) != 0; }
    public synchronized int getReadLockCount() { return readers; }

    public synchronized void unlockRead(long stamp) {
        if ((stamp & READ_BITS) == 0 || (stamp & VERSION_BITS) != (state & VERSION_BITS) || readers == 0) {
            throw new IllegalMonitorStateException();
        }
        readers--;
        state = (state & VERSION_BITS) | Math.min(readers, 126);
        if (readers == 0) notifyAll();
    }

    public synchronized void unlockWrite(long stamp) {
        if (stamp != state || (stamp & WRITE_BIT) == 0) throw new IllegalMonitorStateException();
        state += WRITE_BIT;
        if (state == 0) state = ORIGIN;
        notifyAll();
    }
}
