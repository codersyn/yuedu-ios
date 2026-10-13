import org.teavm.model.*;
import org.teavm.model.instructions.*;
import org.teavm.model.util.*;

public final class CompilerArrayTypeCheck {
    static void check(ValueType item, ArrayElementType element, VariableType scalar, VariableType nested, int dimensions) {
        ValueType input = ValueType.arrayOf(item), output = item;
        if (dimensions == 2) { input = ValueType.arrayOf(input); output = ValueType.arrayOf(item); }
        Program program = new Program();
        program.createVariable();
        Variable array = program.createVariable(), index = program.createVariable(), value = program.createVariable();
        BasicBlock block = program.createBasicBlock();
        IntegerConstantInstruction zero = new IntegerConstantInstruction(); zero.setReceiver(index); zero.setConstant(0); block.add(zero);
        GetElementInstruction read = new GetElementInstruction(dimensions == 2 ? ArrayElementType.OBJECT : element);
        read.setArray(array); read.setIndex(index); read.setReceiver(value); block.add(read);
        ExitInstruction exit = new ExitInstruction(); exit.setValueToReturn(value); block.add(exit);
        TypeInferer infer = new TypeInferer();
        infer.inferTypes(program, new MethodReference("SyntheticArrayTypes", "element", input, output));
        VariableType expected = dimensions == 1 ? scalar : nested;
        if (infer.typeOf(value.getIndex()) != expected) throw new AssertionError("Array element " + item + "/" + dimensions
                + ": expected " + expected + ", actual " + infer.typeOf(value.getIndex()));
    }
    public static void main(String[] args) {
        ValueType[] items = {ValueType.BYTE,ValueType.SHORT,ValueType.CHARACTER,ValueType.INTEGER,ValueType.LONG,ValueType.FLOAT,ValueType.DOUBLE,ValueType.object("java.lang.String")};
        ArrayElementType[] elements = {ArrayElementType.BYTE,ArrayElementType.SHORT,ArrayElementType.CHAR,ArrayElementType.INT,ArrayElementType.LONG,ArrayElementType.FLOAT,ArrayElementType.DOUBLE,ArrayElementType.OBJECT};
        VariableType[] scalars = {VariableType.INT,VariableType.INT,VariableType.INT,VariableType.INT,VariableType.LONG,VariableType.FLOAT,VariableType.DOUBLE,VariableType.OBJECT};
        VariableType[] nested = {VariableType.BYTE_ARRAY,VariableType.SHORT_ARRAY,VariableType.CHAR_ARRAY,VariableType.INT_ARRAY,VariableType.LONG_ARRAY,VariableType.FLOAT_ARRAY,VariableType.DOUBLE_ARRAY,VariableType.OBJECT_ARRAY};
        boolean onlyDouble = args.length > 0 && args[0].equals("double");
        for (int i = 0; i < items.length; i++) {
            if (onlyDouble && i != 6) continue;
            check(items[i],elements[i],scalars[i],nested[i],1);check(items[i],elements[i],scalars[i],nested[i],2);
        }
        if(args.length>0 && !onlyDouble)throw new AssertionError("Intentional array inference mismatch");
        System.out.println("PASS " + (onlyDouble ? 2 : 16) + " original array element-only type edges");
    }
}
