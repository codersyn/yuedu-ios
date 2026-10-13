import org.teavm.model.*;
import org.teavm.model.instructions.*;
import org.teavm.model.util.*;

public final class CompilerErasedArrayTypeCheck {
    static void check(ArrayElementType element, VariableType expected, boolean restored, boolean unwrapped) {
        Program program = new Program();
        program.createVariable();
        Variable input = program.createVariable(), index = program.createVariable();
        Variable array = program.createVariable(), data = program.createVariable(), value = program.createVariable();
        BasicBlock block = program.createBasicBlock();
        IntegerConstantInstruction zero = new IntegerConstantInstruction();
        zero.setReceiver(index); zero.setConstant(0); block.add(zero);
        if (restored) {
            InvokeInstruction pop = new InvokeInstruction();
            pop.setType(InvocationType.VIRTUAL); pop.setInstance(input); pop.setReceiver(array);
            pop.setMethod(new MethodReference("org.teavm.runtime.Fiber", "popObject", ValueType.object("java.lang.Object")));
            block.add(pop);
        } else {
            AssignInstruction assign = new AssignInstruction();
            assign.setAssignee(input); assign.setReceiver(array); block.add(assign);
        }
        if (unwrapped) {
            UnwrapArrayInstruction unwrap = new UnwrapArrayInstruction(element);
            unwrap.setArray(array); unwrap.setReceiver(data); block.add(unwrap);
        } else {
            AssignInstruction assign = new AssignInstruction();
            assign.setAssignee(array); assign.setReceiver(data); block.add(assign);
        }
        GetElementInstruction read = new GetElementInstruction(element);
        read.setArray(data); read.setIndex(index); read.setReceiver(value); block.add(read);
        ExitInstruction exit = new ExitInstruction(); exit.setValueToReturn(value); block.add(exit);
        TypeInferer infer = new TypeInferer();
        ValueType output;
        switch (element) {
            case BYTE: case SHORT: case CHAR: case INT: output = ValueType.INTEGER; break;
            case LONG: output = ValueType.LONG; break;
            case FLOAT: output = ValueType.FLOAT; break;
            case DOUBLE: output = ValueType.DOUBLE; break;
            default: output = ValueType.object("java.lang.Object");
        }
        infer.inferTypes(program, new MethodReference("SyntheticErasedArrayTypes", "element",
                ValueType.object(restored ? "org.teavm.runtime.Fiber" : "java.lang.Object"), output));
        if (infer.typeOf(value.getIndex()) != expected) throw new AssertionError("Erased array " + element
                + "/restored=" + restored + "/unwrapped=" + unwrapped + ": expected " + expected
                + ", actual " + infer.typeOf(value.getIndex()));
    }

    public static void main(String[] args) {
        ArrayElementType[] elements = {ArrayElementType.BYTE, ArrayElementType.SHORT, ArrayElementType.CHAR,
                ArrayElementType.INT, ArrayElementType.LONG, ArrayElementType.FLOAT, ArrayElementType.DOUBLE,
                ArrayElementType.OBJECT};
        VariableType[] types = {VariableType.INT, VariableType.INT, VariableType.INT, VariableType.INT,
                VariableType.LONG, VariableType.FLOAT, VariableType.DOUBLE, VariableType.OBJECT};
        boolean onlyDouble = args.length > 0 && args[0].equals("double");
        for (int i = 0; i < elements.length; i++) {
            if (onlyDouble && i != 6) continue;
            for (boolean restored : new boolean[]{false, true}) {
                for (boolean unwrapped : new boolean[]{false, true}) {
                    check(elements[i], types[i], restored, unwrapped);
                }
            }
        }
        if (args.length > 0 && !onlyDouble) throw new AssertionError("Intentional erased array inference mismatch");
        System.out.println("PASS " + (onlyDouble ? 4 : 32) + " erased array opcode types");
    }
}
