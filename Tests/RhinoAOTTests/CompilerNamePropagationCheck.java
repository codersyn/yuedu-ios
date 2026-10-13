import java.util.*;
import org.teavm.classlib.*;
import org.teavm.common.ServiceRepository;
import org.teavm.dependency.*;
import org.teavm.diagnostics.Diagnostics;
import org.teavm.model.*;
import org.teavm.parsing.resource.ResourceProvider;
import org.teavm.reflection.*;

/** Synthetic method declarations only; tests real dependency nodes, not the JDK runtime. */
public final class CompilerNamePropagationCheck {
    static final String TARGET = "SyntheticNamedClass", DENIED = "SyntheticDeniedClass";
    static final MethodReference NAME = new MethodReference(Class.class, "getName", String.class);
    static ClassHolder cls(String name, MethodReference... methods) {
        ClassHolder holder = new ClassHolder(name);
        if (!name.equals("java.lang.Object")) holder.setParent("java.lang.Object");
        for (MethodReference ref : methods) {
            MethodHolder method = new MethodHolder(ref.getDescriptor());
            method.getModifiers().add(ElementModifier.NATIVE);
            if (ref.getName().equals("forName") || ref.getName().equals("createClass")) method.getModifiers().add(ElementModifier.STATIC);
            holder.addMethod(method);
        }
        return holder;
    }
    static void check(boolean late, boolean longForm) {
        MethodReference shortName = new MethodReference(Class.class,"forName",String.class,Class.class);
        MethodReference longName = new MethodReference(Class.class,"forName",String.class,boolean.class,ClassLoader.class,Class.class);
        Map<String,ClassHolder> classes = new HashMap<>();
        for (String name : new String[]{"java.lang.Object","java.lang.String","java.lang.ClassLoader",TARGET,DENIED}) classes.put(name,cls(name));
        classes.put("java.lang.Class",cls("java.lang.Class",NAME,shortName,longName,
                new MethodReference(Class.class,"createClass",org.teavm.runtime.reflect.ClassInfo.class,Class.class)));
        classes.put("org.teavm.runtime.reflect.ClassInfo",cls("org.teavm.runtime.reflect.ClassInfo",
                new MethodReference(org.teavm.runtime.reflect.ClassInfo.class,"classObject",Class.class)));
        classes.put("org.teavm.runtime.StringInfo",cls("org.teavm.runtime.StringInfo",
                new MethodReference(org.teavm.runtime.StringInfo.class,"getStringObject",String.class)));
        Diagnostics diagnostics = new Diagnostics() {
            public void error(CallLocation location,String text,Object...args) { throw new AssertionError(text); }
            public void warning(CallLocation location,String text,Object...args) { throw new AssertionError(text); }
        };
        ServiceRepository services = new ServiceRepository() { public <T>T getService(Class<T> type) { return null; } };
        PreciseDependencyAnalyzer analyzer = new PreciseDependencyAnalyzer(classes::get,ResourceProvider.EMPTY,
                CompilerNamePropagationCheck.class.getClassLoader(),services,diagnostics,new ReferenceCache(),
                new String[0],Properties::new);
        ArrayList<ReflectionSupplier> suppliers = new ArrayList<>();
        suppliers.add(new ReflectionSupplier() {
            public boolean isClassFoundByName(ReflectionContext context,String name) { return name.equals(TARGET); }
        });
        analyzer.addDependencyListener(new ReflectionDependencyListener(suppliers,new AnnotationGenerationHelper()));
        analyzer.initDependencies();
        DependencyAgent agent = analyzer.getAgent();
        if (!late) { agent.linkClass(TARGET); agent.linkClass(DENIED); }
        MethodDependency lookup = agent.linkMethod(longForm ? longName : shortName);
        lookup.use();
        if (late) { agent.linkClass(TARGET); agent.linkClass(DENIED); }
        analyzer.processDependencies();
        List<ValueType> actual = Arrays.asList(lookup.getResult().getClassValueNode().getTypes());
        if (!actual.contains(ValueType.object(TARGET)) || actual.contains(ValueType.object(DENIED)))
            throw new AssertionError("Named lookup propagation late="+late+"/long="+longForm+": "+actual);
        List<ValueType> names = Arrays.asList(agent.linkMethod(NAME).getVariable(0).getClassValueNode().getTypes());
        if (!names.contains(ValueType.object(TARGET)) || names.contains(ValueType.object(DENIED)))
            throw new AssertionError("Named metadata propagation late="+late+"/long="+longForm+": "+names);
    }
    public static void main(String[] args) {
        boolean onlyLong = args.length > 0 && args[0].equals("long");
        for (boolean late : new boolean[]{false,true}) for (boolean longForm : new boolean[]{false,true}) {
            if (!onlyLong || longForm) check(late,longForm);
        }
        if (args.length!=0 && !onlyLong) throw new AssertionError("Intentional named-class mismatch");
        System.out.println("PASS " + (onlyLong ? 2 : 4) + " real named-class dependency orders/overloads and denied-class isolation");
    }
}
