
public enum FileError extends Error
{
    NotFound = { code = 1 }
}

public class File
{
    # 判断文件是否存在
    # 类似 C# File.Exists(string path)
    static bool exists(string path)
    {
        ret SystemFileExists(path)
    }

    # 删除文件
    # 类似 C# File.Delete(string path)
    static bool delete(string path)
    {
        ret SystemFileDelete(path)
    }

    # 复制文件
    # 类似 C# File.Copy(string src, string dst)
    static bool copy(string src, string dst)
    {
        ret SystemFileCopy(src, dst)
    }

    # 移动/重命名文件
    # 类似 C# File.Move(string src, string dst)
    static bool move(string src, string dst)
    {
        ret SystemFileMove(src, dst)
    }

    # 获取文件大小（字节）
    # 类似 C# new FileInfo(path).Length
    static Int64 getSize(string path)
    {
        ret SystemFileGetSize(path)
    }

    # 读取文件全部文本
    # 类似 C# File.ReadAllText(string path)
    static string readAllText(string path)
    {
        ret SystemFileReadAllText(path)
    }

    # 写入文件全部文本（覆盖）
    # 类似 C# File.WriteAllText(string path, string content)
    static bool writeAllText(string path, string content)
    {
        ret SystemFileWriteAllText(path, content)
    }

    # 追加文本到文件末尾
    # 类似 C# File.AppendAllText(string path, string content)
    static bool appendText(string path, string content)
    {
        ret SystemFileAppendText(path, content)
    }

    # ── 流式接口（STREAM_DESIGN.md §4.4）──

    # 打开只读文件流
    # 类似 C# File.OpenRead(string path)
    static FileStream openRead( string path ) throws
    {
        var fs = FileStream( path, FileMode.Read, FileAccess.Read )
        ret fs
    }

    # 打开写文件流（存在则截断）
    # 类似 C# File.OpenWrite(string path)
    static FileStream openWrite( string path ) throws
    {
        var fs = FileStream( path, FileMode.Write )
        ret fs
    }

    # 读取文件全部字节
    # 类似 C# File.ReadAllBytes(string path)
    static UInt8Array readAllBytes( string path ) throws
    {
        var fs = FileStream( path, FileMode.Read, FileAccess.Read )
        var buf = fs.readAll( 0 )
        fs.close()
        ret buf.toArray()
    }

    # 写入字节到文件（覆盖）
    # 类似 C# File.WriteAllBytes(string path, byte[] bytes)
    static bool writeAllBytes( string path, UInt8Array bytes ) throws
    {
        var src = ByteBuffer.fromBytes( bytes )
        var fs = FileStream( path, FileMode.Write )
        fs.write( src )
        fs.close()
        ret true
    }

    # ── 协程异步形态（直接返回 Task，调用方 await 取回结果）──
    # 语义:
    #   - 与同步方法一一对应，命名加 Async 后缀（对齐 C# File.ReadAllTextAsync 等）
    #   - 调用处立即返回 Task，不等待；实际 IO 在协程体内执行，await 时取回结果
    #   - Task 非泛型，await 结果需 as 到目标类型（见下方用法）
    #   - 异常向 await 该 Task 的等待者重抛，故这些方法无需 throws 声明
    #   - 并发读多个文件：var ta = File.readAllTextAsync("a.txt"); var tb = ...;
    #     Coroutine.waitAll2( ta, tb ) 之后分别 await
    #
    # 用法:
    #   var t   = File.readAllTextAsync( "a.txt" )
    #   var txt = await t as string
    #
    #   var tb  = File.readAllBytesAsync( "b.bin" )
    #   var bin = await tb as UInt8Array
    #
    # 注意: SystemFile* 为阻塞式系统调用，协程体执行期间调度器仍会被占用；
    #       本组方法提供的是"调用处不等待 + 可 waitAll/waitAny 聚合 + 异常延后到 await"
    #       的协程语义，而非真正的后台线程 IO。

    # 异步读取文件全部文本
    # 类似 C# File.ReadAllTextAsync(string path)
    static Task readAllTextAsync( string path )
    {
        ret spawn File.readAllText( path )
    }

    # 异步读取文件全部字节
    # 类似 C# File.ReadAllBytesAsync(string path)
    static Task readAllBytesAsync( string path )
    {
        function fn = function( string p )
        {
            ret File.readAllBytes( p )
        }
        ret Coroutine.spawnClosure1( fn, path )
    }

    # 异步写入文件全部文本（覆盖）
    # 类似 C# File.WriteAllTextAsync(string path, string content)
    static Task writeAllTextAsync( string path, string content )
    {
        function fn = function( string p, string c )
        {
            ret File.writeAllText( p, c )
        }
        ret Coroutine.spawnClosure2( fn, path, content )
    }

    # 异步写入字节到文件（覆盖）
    # 类似 C# File.WriteAllBytesAsync(string path, byte[] bytes)
    static Task writeAllBytesAsync( string path, UInt8Array bytes )
    {
        function fn = function( string p, UInt8Array b )
        {
            ret File.writeAllBytes( p, b )
        }
        ret Coroutine.spawnClosure2( fn, path, bytes )
    }

    # 异步追加文本到文件末尾
    # 类似 C# File.AppendAllTextAsync(string path, string content)
    static Task appendTextAsync( string path, string content )
    {
        function fn = function( string p, string c )
        {
            ret File.appendText( p, c )
        }
        ret Coroutine.spawnClosure2( fn, path, content )
    }
}
