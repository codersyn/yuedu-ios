import Foundation

/// Fixed AOSP Character.isWhitespace branches, with non-BMP ICU values verified exhaustively.
/// Unlike current Unicode categories, this Android method retains U+180E as whitespace.
enum ScriptStringWhitespace {
    static let javascript = #"""
    function stringWhitespace(value){
      if((value>=28&&value<=32)||(value>=9&&value<=13))return true;
      if(value<4096)return false;
      if(value===5760||value===6158)return true;
      if(value<8192||value===8199||value===8239)return false;
      if(value<=65535)return value<=8202||value===8232||value===8233||value===8287||value===12288;
      return false;
    }
    """#
}
