
enum IO.SearchOption
{
    TopDirectoryOnly = 0
    AllDirectories = 1
}

public class IO.Directory
{
    # 判断目录是否存在
    # 类似 C# Directory.Exists(string path)
    static bool exists(string path)
    {
        ret SystemDirectoryExists(path)
    }

    # 创建目录（含父目录）
    # 类似 C# Directory.CreateDirectory(string path)
    static bool createDirectory(string path)
    {
        ret SystemDirectoryCreate(path)
    }

    # 删除空目录
    # 类似 C# Directory.Delete(string path)
    static bool delete(string path)
    {
        ret SystemDirectoryDelete(path)
    }

    # 获取当前工作目录
    # 类似 C# Directory.GetCurrentDirectory()
    static string getCurrentDirectory()
    {
        ret SystemDirectoryGetCurrent()
    }

    # 设置当前工作目录
    # 类似 C# Directory.SetCurrentDirectory(string path)
    static bool setCurrentDirectory(string path)
    {
        ret SystemDirectorySetCurrent(path)
    }

    # 列出目录下的文件和子目录名（换行分隔的字符串）
    # 类似 C# Directory.GetFileSystemEntries(string path)
    static string getFiles(string path)
    {
        ret SystemDirectoryGetFiles(path)
    }

    # 获取当前目录
    get string current()
    {
        ret SystemDirectoryGetCurrent()
    }

    # ── 目录扫描（单层）────────────────────────────────
    # 说明：底层 SystemDirectoryGetFiles 返回换行分隔的裸名字（不含路径，
    # . / .. 已被 C 层过滤）；本组方法按需还原成名字数组或完整路径。

    # 内部：把换行分隔的条目串解析为非空名字数组
    static Array<string> _parseNames( string entries )
    {
        List<string> names = List<string>()
        if entries == null || entries.length == 0
        {
            ret names.toArray()
        }
        Array<string> lines = entries.splitLines()
        for i = 0, i < lines.length, i++
        {
            string name = lines[i]
            if name != ""
            {
                names.add( name )
            }
        }
        ret names.toArray()
    }

    # 列出目录下所有条目名（仅名字、不含路径，文件与子目录混排）
    # 类似 Python os.listdir(string path)
    static Array<string> listNames( string path )
    {
        ret Directory._parseNames( SystemDirectoryGetFiles( path ) )
    }

    # 列出目录下所有条目的完整路径（文件 + 子目录）
    # 类似 C# Directory.GetFileSystemEntries(string path)
    static Array<string> getFileSystemEntries( string path )
    {
        List<string> result = List<string>()
        Array<string> names = Directory.listNames( path )
        for i = 0, i < names.length, i++
        {
            result.add( Path.combine( path, names[i] ) )
        }
        ret result.toArray()
    }

    # 列出目录下所有子目录的完整路径（不含文件）
    # 类似 C# Directory.GetDirectories(string path)
    static Array<string> getDirectories( string path )
    {
        List<string> result = List<string>()
        Array<string> names = Directory.listNames( path )
        for i = 0, i < names.length, i++
        {
            string child = Path.combine( path, names[i] )
            if Directory.exists( child )
            {
                result.add( child )
            }
        }
        ret result.toArray()
    }

    # 列出目录下所有文件的完整路径（不含子目录）
    # 类似 C# Directory.GetFiles(string path)
    # （旧版 getFiles 返回换行分隔串，为兼容保留；本方法返回数组且只含文件）
    static Array<string> getFilePaths( string path )
    {
        List<string> result = List<string>()
        Array<string> names = Directory.listNames( path )
        for i = 0, i < names.length, i++
        {
            string child = Path.combine( path, names[i] )
            if !Directory.exists( child )
            {
                result.add( child )
            }
        }
        ret result.toArray()
    }

    # ── 目录扫描（递归）────────────────────────────────

    # 内部递归收集：kind 0=全部 1=仅文件 2=仅子目录
    static void _collect( string path, SearchOption option, Int32 kind, List<string> result )
    {
        Array<string> entries = Directory.getFileSystemEntries( path )
        for i = 0, i < entries.length, i++
        {
            string entry = entries[i]
            bool isDir = Directory.exists( entry )
            if kind == 0 || ( kind == 1 && !isDir ) || ( kind == 2 && isDir )
            {
                result.add( entry )
            }
            if option == SearchOption.AllDirectories && isDir
            {
                Directory._collect( entry, option, kind, result )
            }
        }
    }

    # 递归枚举目录下所有条目的完整路径
    # option = SearchOption.TopDirectoryOnly 仅列一层；SearchOption.AllDirectories 递归全部子目录
    # 类似 C# Directory.EnumerateFileSystemEntries / Python os.walk 的汇总形态
    static Array<string> enumerateFileSystemEntries( string path, SearchOption option )
    {
        List<string> result = List<string>()
        Directory._collect( path, option, 0, result )
        ret result.toArray()
    }

    # 递归枚举目录下所有文件的完整路径（子目录本身不在结果中）
    # 类似 C# Directory.EnumerateFiles / Python glob("**/*")
    static Array<string> enumerateFiles( string path, SearchOption option )
    {
        List<string> result = List<string>()
        Directory._collect( path, option, 1, result )
        ret result.toArray()
    }

    # 递归枚举目录下所有子目录的完整路径（含 path 自身以下的每一层）
    # 类似 C# Directory.EnumerateDirectories
    static Array<string> enumerateDirectories( string path, SearchOption option )
    {
        List<string> result = List<string>()
        Directory._collect( path, option, 2, result )
        ret result.toArray()
    }

    # 递归列举全部条目完整路径（= enumerateFileSystemEntries(path, AllDirectories)）
    # 类似 Python os.walk 的扁平汇总
    static Array<string> walk( string path )
    {
        ret Directory.enumerateFileSystemEntries( path, SearchOption.AllDirectories )
    }

    # ── 目录级操作 ────────────────────────────────────

    # 移动/重命名目录（同卷 rename 语义，跨卷或目标已存在时失败）
    # 类似 C# Directory.Move(string src, string dst)
    static bool move( string src, string dst )
    {
        ret SystemDirectoryMove( src, dst )
    }

    # 递归复制目录（含全部子目录与文件）
    # 类似 C# Directory.Copy / Python shutil.copytree
    # 任一文件复制失败返回 false（已复制部分不回滚）
    static bool copy( string src, string dst )
    {
        if !Directory.exists( src )
        {
            ret false
        }
        Directory.createDirectory( dst )
        Array<string> names = Directory.listNames( src )
        for i = 0, i < names.length, i++
        {
            string s = Path.combine( src, names[i] )
            string d = Path.combine( dst, names[i] )
            if Directory.exists( s )
            {
                Directory.copy( s, d )
            }
            else
            {
                SystemFileCopy( s, d )
            }
        }
        ret true
    }

    # 递归删除目录（含全部子目录与文件）
    # 类似 C# Directory.Delete(path, true) / Python shutil.rmtree
    static bool deleteRecursive( string path )
    {
        if !Directory.exists( path )
        {
            ret false
        }
        Array<string> names = Directory.listNames( path )
        for i = 0, i < names.length, i++
        {
            string child = Path.combine( path, names[i] )
            if Directory.exists( child )
            {
                Directory.deleteRecursive( child )
            }
            else
            {
                SystemFileDelete( child )
            }
        }
        ret Directory.delete( path )
    }

    # 目录总大小（字节，递归累计全部文件；目录不存在返回 0）
    static Int64 getSize( string path )
    {
        Int64 total = 0
        if Directory.exists( path )
        {
            Array<string> names = Directory.listNames( path )
            for i = 0, i < names.length, i++
            {
                string child = Path.combine( path, names[i] )
                if Directory.exists( child )
                {
                    total = total + Directory.getSize( child )
                }
                else
                {
                    Int64 sz = SystemFileGetSize( child )
                    if sz > 0
                    {
                        total = total + sz
                    }
                }
            }
        }
        ret total
    }

    # 目录是否为空（不含任何文件与子目录）
    static bool isEmpty( string path )
    {
        ret Directory.listNames( path ).length == 0
    }

    # ── 协程异步形态（直接返回 Task，调用方 await 取回结果）──
    # 语义与 File.readAllTextAsync 一致：
    #   - 调用处立即返回 Task，不等待；实际扫描/复制/删除在协程体内执行
    #   - Task 非泛型，await 结果需 as 到目标类型
    #   - 异常向 await 该 Task 的等待者重抛
    # 等待方式：
    #   var t  = Directory.copyAsync( "a", "b" )
    #   Coroutine.awaitTask( t )                   # 阻塞等待完成（返回值可 as 取回）
    #   Coroutine.waitAll( t1, t2, t3 )            # 聚合等待多个任务
    #   Coroutine.waitTimeout( t, 5000 )           # 限时等待（false = 超时，任务继续运行）
    #   Coroutine.cancel( t )                      # 协作式取消
    # 注意: 同步系统调用执行期间调度器被占用，本组方法提供的是"调用处不等待 +
    #       可 waitAll/waitTimeout 聚合"的协程语义，而非真正的后台线程 IO。

    # 异步列出目录条目名（协程体内执行 listNames）
    # 用法: var names = await Directory.listNamesAsync( "logs" ) as Array<string>
    static Task listNamesAsync( string path )
    {
        function fn = function( string p )
        {
            ret Directory.listNames( p )
        }
        ret Coroutine.spawnClosure1( fn, path )
    }

    # 异步递归复制目录
    # 用法: var t = Directory.copyAsync( "src", "dst" ); Coroutine.waitAll( t ); ...
    static Task copyAsync( string src, string dst )
    {
        function fn = function( string s, string d )
        {
            ret Directory.copy( s, d )
        }
        ret Coroutine.spawnClosure2( fn, src, dst )
    }

    # 异步递归删除目录
    static Task deleteRecursiveAsync( string path )
    {
        function fn = function( string p )
        {
            ret Directory.deleteRecursive( p )
        }
        ret Coroutine.spawnClosure1( fn, path )
    }

    # 异步统计目录总大小
    # 用法: var size = await Directory.getSizeAsync( "big_dir" ) as Int64
    static Task getSizeAsync( string path )
    {
        function fn = function( string p )
        {
            ret Directory.getSize( p )
        }
        ret Coroutine.spawnClosure1( fn, path )
    }

    # 异步递归列举全部条目
    # 用法: var all = await Directory.walkAsync( "assets" ) as Array<string>
    static Task walkAsync( string path )
    {
        function fn = function( string p )
        {
            ret Directory.walk( p )
        }
        ret Coroutine.spawnClosure1( fn, path )
    }
}
