import java.util.*;
import org.teavm.ast.*;
import org.teavm.backend.c.analyze.*;

public final class CompilerUsageSetCheck {
    static Statement input(int seed) {
        Random random = new Random(seed);
        SequentialStatement root = new SequentialStatement();
        for (int i=1;i<=8;i++) root.getSequence().add(Statement.assign(Expr.var(i),Expr.constant(i)));
        for (int i=0;i<12;i++) {
            int left=1+random.nextInt(8),right=1+random.nextInt(8);
            Statement assign=Statement.assign(Expr.var(left),Expr.addInt(Expr.var(right),Expr.var(left)));
            switch ((seed+i)%4) {
                case 0: root.getSequence().add(assign); break;
                case 1:
                    root.getSequence().add(Statement.cond(Expr.var(0),List.of(assign),
                        List.of(Statement.assign(Expr.var(right),Expr.var(left))))); break;
                case 2:
                    root.getSequence().add(Statement.loopWhile(Expr.var(0),loop -> List.of(assign,
                        Statement.cond(Expr.var(0),List.of(Statement.exitBlock(loop)))))); break;
                default:
                    TryCatchStatement outer=new TryCatchStatement(),inner=new TryCatchStatement();
                    outer.setExceptionVariable(9); inner.setExceptionVariable(10);
                    inner.getProtectedBody().add(assign);
                    inner.getHandler().add(Statement.assign(Expr.var(right),Expr.var(left)));
                    outer.getProtectedBody().add(inner);
                    outer.getHandler().add(Statement.assign(Expr.var(left),Expr.var(right)));
                    root.getSequence().add(outer);
            }
        }
        root.getSequence().add(Statement.exitFunction(Expr.var(1)));
        return root;
    }
    public static void main(String[] args) {
        if (args.length > 0) {
            if (!args[0].equals("large")) throw new AssertionError("Intentional usage analysis mismatch");
            SequentialStatement root = new SequentialStatement();
            for (int i=0;i<5000;i++) root.getSequence().add(Statement.assign(Expr.var(1),Expr.var(0)));
            root.getSequence().add(Statement.exitFunction(Expr.var(1)));
            AstDefinitionUsageAnalysis analysis = new AstDefinitionUsageAnalysis(); analysis.analyze(root);
            if (analysis.getDefinitions().size()!=5000) throw new AssertionError("Large definition count");
            for (int i=0;i<5000;i++) {
                int expected=i==4999 ? 1 : 0;
                if (analysis.getDefinitions().get(i).getUsages().size()!=expected) throw new AssertionError("Large reaching definition " + i);
            }
            System.out.println("PASS 5000 actual definitions; only final assignment reaches return");
            return;
        }
        for (int seed=0;seed<32;seed++) {
            final int currentSeed = seed;
            Statement root=input(seed);
            IdentityHashMap<TryCatchStatement,Integer> catches=new IdentityHashMap<>();
            IdentityHashMap<AssignmentStatement,Integer> assignments=new IdentityHashMap<>();
            IdentityHashMap<VariableExpr,Integer> usages=new IdentityHashMap<>();
            root.acceptVisitor(new RecursiveVisitor() {
                public void visit(TryCatchStatement statement) { catches.put(statement,catches.size());super.visit(statement); }
                public void visit(AssignmentStatement statement) { assignments.put(statement,assignments.size());super.visit(statement); }
                public void visit(VariableExpr expr) { usages.put(expr,usages.size()); }
            });
            AstDefinitionUsageAnalysis analysis=new AstDefinitionUsageAnalysis();analysis.analyze(root);
            for (var definition:analysis.getDefinitions()) {
                ArrayList<String> uses=new ArrayList<>();
                for(var use:definition.getUsages()) {
                    ArrayList<Integer> live=new ArrayList<>();
                    for(var handler:use.getLiveInCatches())live.add(catches.get(handler));
                    uses.add(usages.get(use.getExpr())+":"+live);
                }
                Collections.sort(uses);
                System.out.println(seed+"/definition="+definition.getId()+"/variable="+definition.getVariableIndex()+"/uses="+uses);
            }
            VolatileDefinitionFinder finder=new VolatileDefinitionFinder();finder.findVolatileDefinitions(root);
            assignments.entrySet().stream().sorted(Comparator.comparingInt(Map.Entry::getValue)).forEach(entry ->
                System.out.println(seedText(currentSeed)+"/assignment="+entry.getValue()+"/backup="+finder.shouldBackup(entry.getKey())));
            catches.entrySet().stream().sorted(Comparator.comparingInt(Map.Entry::getValue)).forEach(handler ->
                System.out.println(currentSeed+"/catch="+handler.getValue()+"/backup="+
                Arrays.toString(finder.variablesToBackup(handler.getKey()))+"/restore="+Arrays.toString(finder.variablesToRestore(handler.getKey()))));
        }
    }
    static String seedText(int value) { return Integer.toString(value); }
}
