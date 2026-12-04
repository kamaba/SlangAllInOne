import Std:IO;

DirectoryTest
{
    # 测试目录创建、判断、删除
    static testCreateExistsDelete()
    {
        Console.println("===== DirectoryTest testCreateExistsDelete =====")
        string path = "test_dir_sl"

        # 初始不存在
        Console.println("exists before = " + IO.Directory.exists(path).toString())

        # 创建
        bool ok = IO.Directory.createDirectory(path)
        Console.println("createDirectory ret = " + ok.toString())
        Console.println("exists after create = " + IO.Directory.exists(path).toString())

        # 删除
        bool del = IO.Directory.delete(path)
        Console.println("delete ret = " + del.toString())
        Console.println("exists after delete = " + IO.Directory.exists(path).toString())
    }

    # 测试获取和设置当前工作目录
    static testCurrentDirectory()
    {
        Console.println("===== DirectoryTest testCurrentDirectory =====")
        string cwd = IO.Directory.getCurrentDirectory()
        Console.println("current dir = " + cwd)

        # 设置当前目录（切到父目录再切回来）
        # 不实际切换以避免影响其他测试，仅打印
        Console.println("getCurrentDirectory ok")
    }

    # 测试列出目录内容
    static testListFiles()
    {
        Console.println("===== DirectoryTest testListFiles =====")
        string path = "test_list_dir"

        # 创建测试目录
        IO.Directory.createDirectory(path)

        # 在目录中创建几个文件
        File.writeAllText(path + "/a.txt", "aaa")
        File.writeAllText(path + "/b.txt", "bbb")
        File.writeAllText(path + "/c.txt", "ccc")

        # 列出目录内容
        string files = IO.Directory.getFiles(path)
        Console.println("getFiles = " + files)

        # 清理
        File.delete(path + "/a.txt")
        File.delete(path + "/b.txt")
        File.delete(path + "/c.txt")
        IO.Directory.delete(path)
    }

    # 测试目录扫描/复制/删除/协程异步等新方法
    static testScanAndOps()
    {
        Console.println("===== DirectoryTest testScanAndOps =====")
        string root = "test_scan_dir"

        # 准备目录树：root/a.txt root/sub/b.txt root/sub/deep/c.txt
        IO.Directory.createDirectory(root + "/sub/deep")
        File.writeAllText(root + "/a.txt", "aaa")
        File.writeAllText(root + "/sub/b.txt", "bbbb")
        File.writeAllText(root + "/sub/deep/c.txt", "ccccc")

        # 单层扫描
        Console.println("listNames.count = " + IO.Directory.listNames(root).length.toString())
        Console.println("getDirectories.count = " + IO.Directory.getDirectories(root).length.toString())
        Console.println("getFilePaths.count = " + IO.Directory.getFilePaths(root).length.toString())

        # 递归枚举
        Console.println("walk.count = " + IO.Directory.walk(root).length.toString())
        Console.println("enumerateFiles(All).count = " + IO.Directory.enumerateFiles(root, IO.SearchOption.AllDirectories).length.toString())

        # isEmpty
        Console.println("isEmpty(sub/deep) = " + IO.Directory.isEmpty(root + "/sub/deep").toString())

        # 大小统计（3 + 4 + 5 = 12）
        Console.println("getSize = " + IO.Directory.getSize(root).toString())

        # 递归复制
        bool copied = IO.Directory.copy(root, root + "_copy")
        Console.println("copy ret = " + copied.toString())
        Console.println("copy exists = " + IO.Directory.exists(root + "_copy").toString())
        Console.println("copy getSize = " + IO.Directory.getSize(root + "_copy").toString())

        # 移动（重命名副本）
        bool moved = IO.Directory.move(root + "_copy", root + "_moved")
        Console.println("move ret = " + moved.toString())
        Console.println("moved exists = " + IO.Directory.exists(root + "_moved").toString())

        # 协程异步：异步删除副本，awaitTask 等待完成
        var t = IO.Directory.deleteRecursiveAsync(root + "_moved")
        t.awaitTask()
        Console.println("async delete exists = " + IO.Directory.exists(root + "_moved").toString())

        # 递归删除原目录
        bool del = IO.Directory.deleteRecursive(root)
        Console.println("deleteRecursive ret = " + del.toString())
        Console.println("exists after delete = " + IO.Directory.exists(root).toString())
    }

    static fun()
    {
        Console.println("===== DirectoryTest =====")
        testCreateExistsDelete()
        testCurrentDirectory()
        testListFiles()
        testScanAndOps()
    }
}
