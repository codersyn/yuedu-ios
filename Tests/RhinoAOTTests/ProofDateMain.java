import org.mozilla.javascript.Context;
import org.mozilla.javascript.Scriptable;

/** Trusted synthetic development input; no book source or original host profile. */
public final class ProofDateMain {
    public static void main(String[] args) {
        Context cx = Context.enter();
        try {
            cx.setLanguageVersion(Context.VERSION_ES6);
            cx.setInterpretedMode(true);
            cx.setMaximumInterpreterStackDepth(1000);
            Scriptable scope = cx.initStandardObjects();
            String code = "(function(){var out=[],methods=['setUTCHours','setUTCMinutes','setUTCSeconds','setUTCMilliseconds','setUTCFullYear','setUTCMonth','setUTCDate'],inputs=[[],[0],[1],[25,61,62,1500],[-1,-2,-3,-4],[NaN],[Infinity],[2001,1,28]],times=[0,946782245006,NaN];for(var t=0;t<times.length;t++)for(var m=0;m<methods.length;m++)for(var a=0;a<inputs.length;a++){var d=new Date(times[t]);var ret=d[methods[m]].apply(d,inputs[a]);out.push([methods[m],t,a,String(ret),String(d.getTime()),String(d.getUTCFullYear()),String(d.getUTCMonth()),String(d.getUTCDate()),String(d.getUTCHours()),String(d.getUTCMinutes()),String(d.getUTCSeconds()),String(d.getUTCMilliseconds())]);}return JSON.stringify(out);})()";
            String result = Context.toString(cx.evaluateString(scope, code, "synthetic-date-proof", 1, null));
            if (args.length != 0) throw new AssertionError("Intentional date result mismatch");
            System.out.println(result);
        } finally { Context.exit(); }
    }
}
