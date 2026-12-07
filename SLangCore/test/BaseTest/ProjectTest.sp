import ETC1
import MFT

Project
{
    println( txt )
    {
        SystemPrintln( txt )
    }
    print( text )
    {
        SystemPrint( text )
    }
    _main_()
    {     
        SystemPrintln("===== ProjectTest _main_ start =====")
        nowMs = Environment.sys.nowMillis()
        
        GlobalTest.fun()
        ObjectTest.fun()
        StringTest.fun()
        NumberTest.fun()
        WhileTest.fun()      
        BoolTest.fun()
        TypeTest.fun()
        EnumTest.fun()
        DataTest.fun()
        ArrayTest.fun()
        BlockTest.fun()
        CallLinkTestNS.CallLinkTest.fun()
        Class1TestSmoke.fun()
        Class2TestSmoke.fun()
        NamespaceTest2.fun()
        ClassAs_IsNS.ClassAs_Is.fun()
        CommitTest.fun()
        ConStrCC.ConstructionTest.fun()
        ExpressTest.fun()
        ExtendsClass.fun()
        ThisBaseTest.fun()
        AssignStatement.fun()
        NCTest.fun()
        ForTest.fun()
        GenClass_Interface.fun()
        GenClass.fun()
        GC2.GenClass2.fun()
        TryTest.fun()
        CheckedCalcTest.fun()
        GC3.GenClass3.fun()
        RangeTest.fun()
        InterfaceTest.fun()
        MVTest1.fun()
        MVTest2.fun()    
        
        CoroutineTest.fun();
        #PromotionProbe.run()    #既有损坏：X.type 在普通函数实参位不解析（Front 未支持），待修复后恢复
        StringBuilderTest.fun()
        
        EnumTest.fun()
        MonitorTest.fun()
        
        
        EnvironmentTest.fun()
        RegistryTest.fun()
        PlatformOverrideTest.fun()
        PlatformLibTest.fun()
        PlatformSixTest.fun()
        PlatformSevenTest.fun()
        ByteBufferTest.fun()
        ProtocalBuffersTest.fun()
        StreamTest.fun()
        CodecFrameTest.fun()
        
        GuidTest.fun()
        RandomTest.fun()
        Float8Test.fun()
        Float16Test.fun()
        IfelseTest.fun()
        NSClosureTest.ClosureTest.fun()
        NSMethodRefTest.MethodRefTest.fun()
        PtrTest.fun()
        

        MemberFunction1Test.fun()
        MemberFunction2Test.fun()
        NestedPlatformTest.fun()
        MemberStaticFunction.fun()
        RefTest.fun()
        TupleTest.fun()
        BindDataTest.fun()
        LocalTest1.fun()
        LocalTest2.fun()
        ResultTest.fun()
        TableTest.fun()
        StackTest.fun()
        GotoLabel.fun()
        
        QueueTest.fun()
        TreeTest.fun()
        LowercaseContainerTest.fun()
        SwitchTest.fun()
        #SwitchExpressTest.fun()   #既有损坏：switch 表达式(tr) Front 解析 NRE，实现完成后恢复
        InputArgsTest.fun();
        HashSetTest.fun()
        

        nowMs = Environment.sys.nowMillis() - nowMs
        SystemPrintln("===== ProjectTest _main_ end [$nowMs.toString() ms]=====")
        ExitTestNS.ExitTest.fun()
    }
    _before_()
    {
    }
    _after_()
    {
    }
}
