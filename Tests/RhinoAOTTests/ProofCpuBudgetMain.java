import org.mozilla.javascript.*;
import org.teavm.interop.Import;

/** Actual thread CPU boundary experiment, not production or an original API. */
public final class ProofCpuBudgetMain {
    @Import(name="proof_thread_cpu_ns") private static native long threadCpuNanos();
    @Import(name="proof_budget_sleep") private static native void sleepNative(int micros);
    private static final long LIMIT = 75000000L;
    private static final class BudgetExceeded extends Error {}
    private static final class CpuUnavailable extends Error {}
    private static long now() {
        long value=threadCpuNanos();
        if(value<0)throw new CpuUnavailable();
        return value;
    }
    private static final class Factory extends ContextFactory {
        long started;
        boolean expired;
        void begin(){started=now();expired=false;}
        void check(){if(expired||now()-started>=LIMIT){expired=true;throw new BudgetExceeded();}}
        protected Context makeContext(){
            Context cx=super.makeContext();cx.setLanguageVersion(Context.VERSION_ES6);
            cx.setInterpretedMode(true);cx.setMaximumInterpreterStackDepth(1000);
            cx.setInstructionObserverThreshold(100);return cx;
        }
        protected void observeInstructionCount(Context cx,int count){check();}
    }
    private static Object eval(Factory factory,Context cx,Scriptable scope,String code){
        factory.check();Object value=cx.evaluateString(scope,code,"trusted-cpu-proof",1,null);
        factory.check();return value;
    }
    private static int checks;
    private static void expired(Factory factory,Context cx,Scriptable scope,String code){
        factory.begin();boolean caught=false;
        try{eval(factory,cx,scope,code);}catch(BudgetExceeded error){caught=true;}
        if(!caught||!factory.expired)throw new AssertionError("CPU limit escaped host");
        factory.begin();if(Context.toNumber(eval(factory,cx,scope,"40+2"))!=42)throw new AssertionError("Context did not recover");
        checks++;
    }
    public static void main(String[] args){
        boolean expectClockFailure=args.length==1 && args[0].equals("clock-fail");
        if(args.length!=0 && !expectClockFailure)throw new AssertionError("Intentional CPU boundary mismatch");
        Factory factory=new Factory();ContextFactory.initGlobal(factory);
        Context cx=Context.enter();
        try{
            Scriptable scope=cx.initStandardObjects();
            if(expectClockFailure){
                boolean rejected=false;try{factory.begin();}catch(CpuUnavailable error){rejected=true;}
                if(!rejected)throw new AssertionError("Clock failure was not rejected");
                System.out.println("PASS actual unavailable CPU clock rejected before script");return;
            }
            if(cx.hasFeature(Context.FEATURE_ENHANCED_JAVA_ACCESS))throw new AssertionError("Catchable Java Error profile");
            ScriptableObject.putProperty(scope,"pause",new BaseFunction(){
                public Object call(Context c,Scriptable s,Scriptable t,Object[] a){sleepNative(150000);return Undefined.instance;}});
            ScriptableObject.putProperty(scope,"spin",new BaseFunction(){
                public Object call(Context c,Scriptable s,Scriptable t,Object[] a){
                    long duration=(long)Context.toNumber(a[0])*1000000L;long start=now();
                    while(now()-start<duration){}return Undefined.instance;}});
            expired(factory,cx,scope,"while(true){}");
            expired(factory,cx,scope,"try{while(true){}}catch(e){'source-caught';}");
            expired(factory,cx,scope,"while(true){try{while(true){}}catch(e){}}");
            expired(factory,cx,scope,"spin(90);42");
            factory.begin();eval(factory,cx,scope,"spin(40);1");
            boolean caught=false;try{eval(factory,cx,scope,"spin(40);2");}catch(BudgetExceeded error){caught=true;}
            if(!caught||!factory.expired)throw new AssertionError("Separate calls reset cumulative budget");checks++;
            factory.begin();if(Context.toNumber(eval(factory,cx,scope,"pause();42"))!=42)throw new AssertionError("Sleep counted as CPU");checks++;
            factory.begin();if(!"ordinary".equals(Context.toString(eval(factory,cx,scope,"try{throw Error('ordinary');}catch(e){e.message}"))))throw new AssertionError("Ordinary errors changed");checks++;
            System.out.println("PASS actual thread CPU cases="+checks+"; catch resistance, native work, cumulative calls, wait and recovery");
        }finally{Context.exit();}
    }
}
