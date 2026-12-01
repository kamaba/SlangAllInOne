import Std;

FileTest
{
    # 测试文件写入和读取
    static testWriteRead()
    {
        Console.println("===== FileTest testWriteRead =====")
        string path = "test_file_io.txt"
        string content = "Hello, File I/O!\nSecond line.\nThird line."

        # 写入文件
        bool ok = File.writeAllText(path, content)
        Console.println("writeAllText ret = " + ok.toString())

        # 验证文件存在
        bool ex = File.exists(path)
        Console.println("exists = " + ex.toString())

        # 读取文件
        string read = File.readAllText(path)
        Console.println("readAllText = " + read)

        # 获取文件大小
        Int64 size = File.getSize(path)
        Console.println("getSize = " + size.toString())

        # 清理
        bool del = File.delete(path)
        Console.println("delete = " + del.toString())
        Console.println("exists after delete = " + File.exists(path).toString())
    }

    # 测试文件追加
    static testAppend()
    {
        Console.println("===== FileTest testAppend =====")
        string path = "test_append.txt"

        # 初始写入
        File.writeAllText(path, "Line 1\n")
        Console.println("after write: " + File.readAllText(path))

        # 追加
        File.appendText(path, "Line 2\n")
        Console.println("after append: " + File.readAllText(path))

        # 再追加
        File.appendText(path, "Line 3\n")
        Console.println("after append2: " + File.readAllText(path))

        # 清理
        File.delete(path)
    }

    # 测试文件复制和移动
    static testCopyMove()
    {
        Console.println("===== FileTest testCopyMove =====")
        string src = "test_copy_src.txt"
        string dst = "test_copy_dst.txt"
        string mv = "test_moved.txt"

        File.writeAllText(src, "copy content")
        Console.println("src exists = " + File.exists(src).toString())

        # 复制
        bool cpOk = File.copy(src, dst)
        Console.println("copy ret = " + cpOk.toString())
        Console.println("dst exists = " + File.exists(dst).toString())
        Console.println("dst content = " + File.readAllText(dst))

        # 移动
        bool mvOk = File.move(src, mv)
        Console.println("move ret = " + mvOk.toString())
        Console.println("src exists after move = " + File.exists(src).toString())
        Console.println("mv exists = " + File.exists(mv).toString())

        # 清理
        File.delete(dst)
        File.delete(mv)
    }

    # 测试协程异步形态（*Async 返回 Task，await 取回；Task 非泛型需 as）
    static testAsync()
    {
        Console.println("===== FileTest testAsync =====")
        string path = "test_async.txt"
        string content = "Hello, async File I/O!"

        # writeAllTextAsync -> await as bool
        Task tw = File.writeAllTextAsync(path, content)
        bool wok = await tw as bool
        Console.println("writeAllTextAsync ret = " + wok.toString())

        # readAllTextAsync -> await as string
        Task tRead = File.readAllTextAsync(path)
        Console.println("task status before await = " + tRead.status.toString())
        string read = await tRead as string
        Console.println("readAllTextAsync = " + read)
        Console.println("task isDead after await = " + tRead.isDead.toString())

        # appendTextAsync
        Task ta = File.appendTextAsync(path, "\nappended")
        bool aok = await ta as bool
        Console.println("appendTextAsync ret = " + aok.toString())

        # readAllBytesAsync / writeAllBytesAsync
        Task tb = File.readAllBytesAsync(path)
        UInt8Array bytes = await tb as UInt8Array
        Console.println("readAllBytesAsync length = " + bytes.length.toString())
        Task twb = File.writeAllBytesAsync(path, bytes)
        bool wbok = await twb as bool
        Console.println("writeAllBytesAsync ret = " + wbok.toString())

        # 并发：两个 Task waitAll2 后分别取回
        Task ta1 = File.readAllTextAsync(path)
        Task ta2 = File.readAllTextAsync(path)
        Coroutine.waitAll2(ta1, ta2)
        string s1 = await ta1 as string
        string s2 = await ta2 as string
        Console.println("waitAll2 same = " + (s1 == s2).toString())

        # 清理
        File.delete(path)
        Console.println("exists after delete = " + File.exists(path).toString())
    }

    static fun()
    {
        Console.println("===== FileTest =====")
        testWriteRead()
        testAppend()
        testCopyMove()
        testAsync()
    }
}
