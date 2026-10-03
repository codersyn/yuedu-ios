package reference
import io.legado.app.data.entities.BaseSource
import io.legado.app.help.ConcurrentRateLimiter
import io.legado.app.help.ReferenceClock
import io.legado.app.exception.ConcurrentException
import io.legado.app.model.analyzeRule.AnalyzeUrl.ConcurrentRecord
import java.lang.reflect.InvocationTargetException
object RateReference {
 private class Source(val sourceKey: String, override var concurrentRate: String?): BaseSource { override fun getKey() = sourceKey }
 private val begin = ConcurrentRateLimiter::class.java.getDeclaredMethod("fetchStart").apply { isAccessible = true }
 private val records = ConcurrentRateLimiter::class.java.getDeclaredField("concurrentRecordMap").apply { isAccessible = true }.get(null) as HashMap<String,ConcurrentRecord>
 private val sources = hashMapOf<String,Source>()
 private val tickets = hashMapOf<String,MutableList<ConcurrentRecord?>>()
 @JvmStatic fun step(key: String, rate: String?, time: Long, action: String): String {
  ReferenceClock.now = time
  val source = sources.getOrPut(key) { Source(key,rate) };source.concurrentRate=rate
  val limiter=ConcurrentRateLimiter(source)
  if(action=="end") {
   val queue=tickets[key];val token=if(queue.isNullOrEmpty()) null else queue.removeAt(0)
   limiter.fetchEnd(token);val state=records[key]
   return "end:"+(state?.frequency?.toString() ?: "none")
  }
  try {
   val token=begin.invoke(limiter) as ConcurrentRecord?
   tickets.getOrPut(key){ mutableListOf() }.add(token)
   return if(token==null) "admit:none" else "admit:${token.isConcurrent}:${token.time}:${token.frequency}"
  } catch(e: InvocationTargetException) {
   val error=e.targetException
   if(error is ConcurrentException)return "wait:${error.waitTime}"
   throw error
  }
 }
}
