# SwitchExpressTest: vvv = switch 表达式测试
# 语法: [Type] vvv = switch 源 { case ...{ tr 值 } default{ tr 值 } }
#       赋值形式: vvv = switch 源 { ... } (目标须为局部变量)
# 语义: tr = 存值入目标变量 + 跳出整个 switch 表达式(不是函数返回)
# 校验: switch 表达式必须有 default 分支; 每个 case/default 分支必须有 tr 返回处理

enum SwitchExprColor extends int
{
    Red = 1
    Green = 2
    Blue = 3
}

SwitchExpressTest
{
    # 注意: 类成员名不能与函数内局部变量重名(局部 int v 与成员 v 冲突会报错),
    # 成员命名为 base_v 避开测试用的局部 v/v2/...
    Class2
    {
        base_v = 0
    }
    Class3 extends Class2
    {
        c3_val = 100
    }

    static fun()
    {
        global.println("========== SwitchExpressTest (start) ==========")

        basicIntTest()
        defaultValueTest()
        parenSourceTest()
        assignFormTest()
        convertNumTest()
        stringTest()
        boolTest()
        enumValueTest()
        typePatternIsTest()
        nestedIfTest()
        loopInsideTest()
        nestedExpressTest()
        stmtSwitchInsideTest()
        multiStatementsTest()

        global.println("========== SwitchExpressTest (end) ==========")
    }

    # 基本形式: int v = switch i { case { tr } default { tr } }
    static basicIntTest()
    {
        global.println("----- basicIntTest -----")

        i = 2
        int v = switch i
        {
            case 1{ tr 10 }
            case 2{ tr 20 }
            case 3{ tr 30 }
            default{ tr -1 }
        }
        global.println("i=2 -> v=" + v.toString() + " (expect 20)")

        i = 3
        int v2 = switch i
        {
            case 1{ tr 10 }
            case 2{ tr 20 }
            default{ tr -1 }
        }
        global.println("i=3 -> v2=" + v2.toString() + " (expect -1)")

        # 多值 case: case 1|2
        i = 2
        int v3 = switch i
        {
            case 1|2{ tr 12 }
            case 3,4{ tr 34 }
            default{ tr -1 }
        }
        global.println("i=2 -> v3=" + v3.toString() + " (expect 12)")

        i = 4
        int v4 = switch i
        {
            case 1|2{ tr 12 }
            case 3,4{ tr 34 }
            default{ tr -1 }
        }
        global.println("i=4 -> v4=" + v4.toString() + " (expect 34)")
    }

    # default 分支兜底
    static defaultValueTest()
    {
        global.println("----- defaultValueTest -----")

        i = 500
        int v = switch i
        {
            case 1{ tr 1 }
            case 2{ tr 2 }
            default{ tr -1 }
        }
        global.println("i=500 -> v=" + v.toString() + " (expect -1)")
    }

    # 带括号的源表达式: switch( x + y )
    static parenSourceTest()
    {
        global.println("----- parenSourceTest -----")

        x = 3
        y = 4
        int v = switch( x + y )
        {
            case 6|7{ tr 67 }
            default{ tr -1 }
        }
        global.println("x+y=7 -> v=" + v.toString() + " (expect 67)")

        x = 1
        y = 1
        int v2 = switch( x + y )
        {
            case 6|7{ tr 67 }
            default{ tr -1 }
        }
        global.println("x+y=2 -> v2=" + v2.toString() + " (expect -1)")
    }

    # 赋值形式: 已有局部变量 v = switch i { ... }
    static assignFormTest()
    {
        global.println("----- assignFormTest -----")

        int v = 0
        i = 1
        v = switch i
        {
            case 1{ tr 100 }
            default{ tr -100 }
        }
        global.println("i=1 -> v=" + v.toString() + " (expect 100)")

        i = 8
        v = switch i
        {
            case 1{ tr 100 }
            default{ tr -100 }
        }
        global.println("i=8 -> v=" + v.toString() + " (expect -100)")
    }

    # 数值类型转换: Num f = switch i { tr 10 } (int -> Num)
    static convertNumTest()
    {
        global.println("----- convertNumTest -----")

        i = 1
        Num f = switch i
        {
            case 1{ tr 10 }
            case 2{ tr 2.5 }
            default{ tr -0.5 }
        }
        global.println("i=1 -> f=" + f.toString() + " (expect 10)")

        i = 2
        Num f2 = switch i
        {
            case 1{ tr 10 }
            case 2{ tr 2.5 }
            default{ tr -0.5 }
        }
        global.println("i=2 -> f2=" + f2.toString() + " (expect 2.5)")
    }

    # 字符串源匹配
    static stringTest()
    {
        global.println("----- stringTest -----")

        s = "green"
        string r = switch s
        {
            case "red"{ tr "R" }
            case "green"|"blue"{ tr "GB" }
            default{ tr "?" }
        }
        global.println("s=green -> r=" + r + " (expect GB)")

        s = "yellow"
        string r2 = switch s
        {
            case "red"{ tr "R" }
            case "green"|"blue"{ tr "GB" }
            default{ tr "?" }
        }
        global.println("s=yellow -> r2=" + r2 + " (expect ?)")
    }

    # 布尔源匹配
    static boolTest()
    {
        global.println("----- boolTest -----")

        b = true
        string r = switch b
        {
            case true{ tr "yes" }
            default{ tr "no" }
        }
        global.println("b=true -> r=" + r + " (expect yes)")

        b = false
        string r2 = switch b
        {
            case true{ tr "yes" }
            default{ tr "no" }
        }
        global.println("b=false -> r2=" + r2 + " (expect no)")
    }

    # 枚举成员匹配
    static enumValueTest()
    {
        global.println("----- enumValueTest -----")

        c = SwitchExprColor.Green
        int v = switch c
        {
            case SwitchExprColor.Red{ tr 1 }
            case SwitchExprColor.Green{ tr 2 }
            case SwitchExprColor.Blue{ tr 3 }
            default{ tr 0 }
        }
        global.println("c=Green -> v=" + v.toString() + " (expect 2)")

        c = SwitchExprColor.Blue
        int v2 = switch c
        {
            case SwitchExprColor.Red{ tr 1 }
            case SwitchExprColor.Green{ tr 2 }
            default{ tr 0 }
        }
        global.println("c=Blue -> v2=" + v2.toString() + " (expect 0)")
    }

    # 类型模式匹配: case is Class3 c3 { tr c3.c3_val }
    static typePatternIsTest()
    {
        global.println("----- typePatternIsTest -----")

        obj = Class3()
        int v = switch obj
        {
            case is Class3 c3{ tr c3.c3_val }
            default{ tr 0 }
        }
        global.println("obj(Class3) -> v=" + v.toString() + " (expect 100)")

        obj2 = Class2()
        int v2 = switch obj2
        {
            case is Class3 c3{ tr c3.c3_val }
            default{ tr 0 }
        }
        global.println("obj2(Class2) -> v2=" + v2.toString() + " (expect 0)")
    }

    # case 体内嵌 if: tr 在 if/else 内
    static nestedIfTest()
    {
        global.println("----- nestedIfTest -----")

        i = 5
        int v = switch i
        {
            case 5
            {
                if i == 5
                {
                    tr 50
                }
                else
                {
                    tr 55
                }
            }
            default{ tr -1 }
        }
        global.println("i=5 -> v=" + v.toString() + " (expect 50)")

        i = 6
        int v2 = switch i
        {
            case 6
            {
                if i == 5
                {
                    tr 50
                }
                else
                {
                    tr 55
                }
            }
            default{ tr -1 }
        }
        global.println("i=6 -> v2=" + v2.toString() + " (expect 55)")
    }

    # case 体内嵌 for 循环: 循环内的 tr 跳出整个 switch 表达式
    static loopInsideTest()
    {
        global.println("----- loopInsideTest -----")

        i = 7
        int v = switch i
        {
            case 7
            {
                # SLang 经典 for: init, cond, step 逗号分隔
                for k = 0, k < 10, k += 1
                {
                    if k == 3
                    {
                        tr k
                    }
                }
                tr 0
            }
            default{ tr -1 }
        }
        global.println("i=7 -> v=" + v.toString() + " (expect 3)")

        i = 8
        int v2 = switch i
        {
            case 8
            {
                for k = 0, k < 3, k += 1
                {
                }
                tr 80
            }
            default{ tr -1 }
        }
        global.println("i=8 -> v2=" + v2.toString() + " (expect 80)")
    }

    # 嵌套 switch 表达式: 内层 tr 只写内层目标，不串扰外层
    static nestedExpressTest()
    {
        global.println("----- nestedExpressTest -----")

        x = 1
        y = 2
        int a = switch x
        {
            case 1
            {
                int b = switch y
                {
                    case 2{ tr 200 }
                    default{ tr -200 }
                }
                tr b
            }
            default{ tr -1 }
        }
        global.println("x=1,y=2 -> a=" + a.toString() + " (expect 200)")

        x = 1
        y = 5
        int a2 = switch x
        {
            case 1
            {
                int b = switch y
                {
                    case 2{ tr 200 }
                    default{ tr -200 }
                }
                tr b
            }
            default{ tr -1 }
        }
        global.println("x=1,y=5 -> a2=" + a2.toString() + " (expect -200)")

        x = 9
        int a3 = switch x
        {
            case 1
            {
                int b = switch y
                {
                    case 2{ tr 200 }
                    default{ tr -200 }
                }
                tr b
            }
            default{ tr -1 }
        }
        global.println("x=9 -> a3=" + a3.toString() + " (expect -1)")
    }

    # 表达式 case 体内嵌语句 switch: 语句 switch 内的 tr 归外层表达式目标
    static stmtSwitchInsideTest()
    {
        global.println("----- stmtSwitchInsideTest -----")

        i = 4
        int v = switch i
        {
            case 4
            {
                j = 4
                switch j
                {
                    case 4
                    {
                        tr 40
                    }
                    default
                    {
                        tr 41
                    }
                }
                tr 44
            }
            default{ tr -1 }
        }
        global.println("i=4 -> v=" + v.toString() + " (expect 40)")

        i = 4
        int v2 = switch i
        {
            case 4
            {
                j = 99
                switch j
                {
                    case 4
                    {
                        tr 40
                    }
                    default
                    {
                        tr 41
                    }
                }
                tr 44
            }
            default{ tr -1 }
        }
        global.println("i=4 -> v2=" + v2.toString() + " (expect 41)")
    }

    # case 体内多条逻辑语句 + 链尾 tr 收尾:
    # 分支可先执行其它逻辑(局部变量/调用/副作用)，最后一条必须是 tr
    static multiStatementsTest()
    {
        global.println("----- multiStatementsTest -----")

        # 局部变量计算后 tr 收尾
        i = 2
        int v = switch i
        {
            case 2
            {
                int x = 10
                x = x + 5
                global.println("case 2: logic executed, x=" + x.toString())
                tr x
            }
            case 3
            {
                global.println("case 3: first statement")
                global.println("case 3: second statement")
                tr 30
            }
            default{ tr -1 }
        }
        global.println("i=2 -> v=" + v.toString() + " (expect 15)")

        # 副作用语句顺序验证(先打印后 tr)
        i = 3
        int v2 = switch i
        {
            case 3
            {
                global.println("case 3: first statement")
                global.println("case 3: second statement")
                tr 30
            }
            default{ tr -1 }
        }
        global.println("i=3 -> v2=" + v2.toString() + " (expect 30)")

        # 嵌套 if 分支内多语句 + tr
        i = 5
        int v3 = switch i
        {
            case 5
            {
                if i == 5
                {
                    int y = 100
                    y = y + 1
                    tr y
                }
                else
                {
                    tr 0
                }
            }
            default{ tr -1 }
        }
        global.println("i=5 -> v3=" + v3.toString() + " (expect 101)")

        # 赋值形式多语句
        int w = 0
        i = 6
        w = switch i
        {
            case 6
            {
                int z = 2
                z = z * 3
                tr z
            }
            default{ tr 0 }
        }
        global.println("i=6 -> w=" + w.toString() + " (expect 6)")

        # 多分支混合: 一个分支多语句收尾 tr, 其余单 tr
        i = 9
        int v4 = switch i
        {
            case 2{ tr 20 }
            case 9
            {
                int m = 7
                m = m * 2
                tr m
            }
            default{ tr -1 }
        }
        global.println("i=9 -> v4=" + v4.toString() + " (expect 14)")
    }
}

# 测试说明：
# - basicIntTest: 基本定义形式、多值 case( | 与 , )。
# - defaultValueTest: default 兜底。
# - parenSourceTest: switch( x + y ) 表达式源。
# - assignFormTest: vvv = switch 赋值形式(已有局部变量)。
# - convertNumTest: tr 整数值写入 Num 目标(隐式数值转换)。
# - stringTest / boolTest: 字符串与布尔源。
# - enumValueTest: 枚举成员匹配。
# - typePatternIsTest: case is Class3 c3 类型模式 + 绑定变量取值。
# - nestedIfTest: tr 位于嵌套 if/else 内。
# - loopInsideTest: tr 位于嵌套 for 内(中途跳出整个表达式)。
# - nestedExpressTest: 嵌套 switch 表达式(内层 tr 不串扰外层目标)。
# - stmtSwitchInsideTest: 表达式体内嵌语句 switch(其 tr 归外层目标)。
# - multiStatementsTest: case 体内多条逻辑语句(局部变量/调用/副作用) + 链尾 tr 收尾。
#
# 预期结果：每行输出与 (expect xx) 一致。
