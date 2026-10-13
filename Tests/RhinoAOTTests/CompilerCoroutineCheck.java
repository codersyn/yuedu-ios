import java.util.Set;
import java.util.HashSet;
import org.teavm.backend.lowlevel.transform.CoroutineTransformation;
import org.teavm.model.*;
import org.teavm.model.instructions.*;

/** Actual compiler model input: the original entry parameter must remain in the suspension frame. */
public final class CompilerCoroutineCheck {
    private static void check(int blockCount, ValueType type, String popName) {
        ClassHolder helper = new ClassHolder("SyntheticAsyncInitializer");
        MethodHolder initializer = new MethodHolder(new MethodDescriptor("<clinit>", ValueType.VOID));
        helper.addMethod(initializer);
        Program program = new Program();
        program.createVariable();
        Variable parameter = program.createVariable();
        BasicBlock first = program.createBasicBlock();
        InitClassInstruction init = new InitClassInstruction();
        init.setClassName(helper.getName());
        init.setLocation(new TextLocation("synthetic-coroutine", 1));
        first.add(init);
        BasicBlock last = first;
        if (blockCount == 2) {
            last = program.createBasicBlock();
            JumpInstruction jump = new JumpInstruction(); jump.setTarget(last); first.add(jump);
        }
        ExitInstruction exit = new ExitInstruction(); exit.setValueToReturn(parameter); last.add(exit);
        new CoroutineTransformation(name -> name.equals(helper.getName()) ? helper : null,
                Set.of(initializer.getReference()), false).apply(program,
                new MethodReference("SyntheticCoroutine", "entry", type, type));
        int savedParameter = 0, restoredIntegers = 0, stateEntries = 0;
        Set<Variable> restoredValues = new HashSet<>();
        for (BasicBlock block : program.getBasicBlocks()) {
            for (Instruction instruction : block) {
                if (instruction instanceof InvokeInstruction call
                        && call.getMethod().getClassName().equals("org.teavm.runtime.Fiber")
                        && call.getMethod().getName().equals(popName)) restoredValues.add(call.getReceiver());
            }
        }
        Set<Variable> liveParameterPhis = new HashSet<>();
        for (BasicBlock block : program.getBasicBlocks()) {
            for (Phi phi : block.getPhis()) {
                boolean fromInitialInput = false, fromSavedInput = false;
                for (Incoming in : phi.getIncomings()) {
                    fromInitialInput |= in.getValue() == parameter;
                    fromSavedInput |= restoredValues.contains(in.getValue());
                }
                if (phi.getIncomings().size() == 2 && fromInitialInput && fromSavedInput) liveParameterPhis.add(phi.getReceiver());
            }
        }
        for (BasicBlock block : program.getBasicBlocks()) {
            for (Instruction instruction : block) {
                if (instruction instanceof InvokeInstruction call && call.getMethod().getClassName().equals("org.teavm.runtime.Fiber")) {
                    if (call.getMethod().getName().equals("push") && call.getArguments().size() == 1
                            && call.getMethod().getDescriptor().equals(new MethodDescriptor("push", type, ValueType.VOID))
                            && liveParameterPhis.contains(call.getArguments().get(0))) savedParameter++;
                    if (call.getMethod().getName().equals(popName)) restoredIntegers++;
                }
                if (instruction instanceof SwitchInstruction branch) stateEntries += branch.getEntries().size();
            }
        }
        if (savedParameter != 1 || liveParameterPhis.size() != 1
                || restoredIntegers != (popName.equals("popInt") ? 2 : 1) || stateEntries != 1) {
            System.err.println("original parameter index " + parameter.getIndex());
            for (BasicBlock block : program.getBasicBlocks()) {
                System.err.println("block " + block.getIndex());
                for (Phi phi : block.getPhis()) {
                    System.err.print("phi " + phi.getReceiver().getIndex());
                    for (Incoming in : phi.getIncomings()) System.err.print(" from " + in.getSource().getIndex() + ":" + in.getValue().getIndex());
                    System.err.println();
                }
                for (Instruction instruction : block) {
                    if (instruction instanceof InvokeInstruction call) {
                        System.err.print(call.getMethod().getName());
                        for (Variable v : call.getArguments()) System.err.print(" arg " + v.getIndex());
                        if (call.getReceiver() != null) System.err.print(" result " + call.getReceiver().getIndex());
                        System.err.println();
                    }
                }
            }
            throw new AssertionError("Suspension frame lost live input: " + savedParameter + "/" + restoredIntegers + "/" + stateEntries);
        }
    }
    public static void main(String[] args) {
        ValueType[] types = {ValueType.INTEGER, ValueType.LONG, ValueType.FLOAT, ValueType.DOUBLE, ValueType.object("java.lang.Object")};
        String[] popNames = {"popInt", "popLong", "popFloat", "popDouble", "popObject"};
        boolean twoOnly = args.length > 0 && args[0].equals("two");
        for (int i = 0; i < types.length; i++) {
            if (!twoOnly) check(1, types[i], popNames[i]);
            check(2, types[i], popNames[i]);
        }
        if (args.length > 0 && !twoOnly) throw new AssertionError("Intentional compiler frame mismatch");
        System.out.println("PASS " + (twoOnly ? 5 : 10) + " typed entry initClass suspension frames and resume states");
    }
}
