import Foundation

/// Injected into a separate WKContentWorld in every frame. Report browser timing entries,
/// never guessed DOM URLs or a page's fetch arguments. Workers have separate timing contexts.
public enum ReaderResourceScript {
    public static func source(handler: String) throws -> String {
        let name = String(decoding: try JSONSerialization.data(withJSONObject: handler, options: [.fragmentsAllowed]), as: UTF8.self)
        return """
        (function(){
          var seen=new Set(),count=0;
          function capture(entry){
            if(!entry || entry.entryType!=='resource' || typeof entry.name!=='string' || seen.has(entry.name))return;
            if(++count>8192){window.webkit.messageHandlers[\(name)].postMessage({limit:true});return;}
            seen.add(entry.name);window.webkit.messageHandlers[\(name)].postMessage({url:entry.name});
          }
          if(typeof PerformanceObserver!=='function'){window.webkit.messageHandlers[\(name)].postMessage({unavailable:true});return;}
          performance.setResourceTimingBufferSize(8192);
          new PerformanceObserver(function(list){list.getEntries().forEach(capture);}).observe({type:'resource',buffered:true});
          performance.getEntriesByType('resource').forEach(capture);
        })();
        """
    }
}
