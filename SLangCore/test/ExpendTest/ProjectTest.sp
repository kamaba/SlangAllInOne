Project
{
    _main_()
    {
        # calculator 已从 ConsoleTest.fun() 中注释掉（交互式阻塞 stdin），可在此单独调用
        LinkedListTest.fun()
        CsvTest.fun()
        ListTest.fun()
        MapTest.fun()
        FileTest.fun()
        DirectoryTest.fun()
       #ConsoleTest.fun()
        DateTimeTest.fun()
        Sqlite3Test.fun()
        CsvTest.fun();
        ModuleGlobalTest.fun()

        # IsolateTest 置于末尾:其 IO 组存在遗留缺陷(闭包捕获 string 到 worker 为空,
        # worker 报错不可发送导致 VM 提前退出),放最后不影响其余测试执行
        #ComponentTest.fun()
        #StreamFileTest.fun()
        #SerializeTest.fun()
        ZlibTest.fun()
        GZipTest.fun()
        Base64Test.fun()
        RegExpTest.fun()
        #EncodingTest.fun() # var 推断暂不支持(Node 层关键字冲突),待 var 语法落地后启用
        #LogTest.fun()
        #IsolateTest.fun()
        # mimalloc host 堆接管回归（按构建变体自动分派禁用/接管断言）
        # LogFatalTest 必须放最末尾：fatal 触发 fatal_halt 硬停，整个进程终止（退出码 1）
        #LogFatalTest.fun()
        MiTest.fun()
        AttributeExcludeTest.fun()
        AttributeRuntimeTest.fun()
        InstanceAttrTest.fun()
        MqttTest.fun()
        # Std/Event 事件系统（EventEmitter + 全局 Event 门面）
        EventTest.fun()
        # runtime 泄漏基线探针（Phase 1，场景报告见 LeakScenarios.sl 头注）
        LeakScenarios.fun()
        # SLangServer P1~P4.5 验收已迁出（2026-10-25）：Server/* 六件 →
        # test/Other/ServerTest/ 独立用例集（宿主选择器 ServerTest）
    }
    _before_()
    {
    }
    _after_()
    {
    }
}
