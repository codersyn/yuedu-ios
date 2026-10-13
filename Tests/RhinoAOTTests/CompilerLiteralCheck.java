import org.teavm.backend.c.generate.*;
public final class CompilerLiteralCheck {
    static final class Writer extends CodeWriter {
        final StringBuilder text=new StringBuilder();
        public CodeWriter fragment(){return this;}
        protected void newLine(){text.append('\n');}
        protected void append(String s){text.append(s);}
        protected void indentBy(int amount){}
        public void flush(){}
        public void source(String file,int line){}
        public void nosource(){}
    }
    public static void main(String[] args) {
        StringBuilder input=new StringBuilder();
        for(int code=0;code<=65535;code++)if(code<0xd800||code>0xdfff)input.append((char)code);
        Writer writer=new Writer();StringPoolGenerator.generateSimpleStringLiteral(writer,input.toString());
        System.out.println("#include <stdint.h>\n#include <stddef.h>\n#include <stdint.h>\ntypedef uint16_t char16_t;\n#include <stdio.h>\n#include <stdlib.h>");
        System.out.println("static const char16_t actual[]=u"+writer.text+";");
        System.out.println("int main(int argc,char**argv){size_t i=0;for(uint32_t c=0;c<=65535;c++){if(c>=0xd800&&c<=0xdfff)continue;if(actual[i++]!=c)abort();}if(i!=63488||sizeof(actual)/sizeof(actual[0])!=63489)abort();if(argc!=1)abort();puts(\"PASS 63488 actual C UTF-16 literal units and chunk boundaries\");return 0;}");
    }
}
