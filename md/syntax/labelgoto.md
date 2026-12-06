# 标签与跳转（label / goto）

`label` 用于给当前函数中的一个位置命名，`goto` 用于跳转到该位置。二者通常在普通顺序控制流之外做定向跳转，例如跳出多层嵌套、集中收尾或用跳转组织循环。

> **重要：`goto` 只能跳转到当前函数内定义的标签。** 标签不是全局符号，不能写 `命名空间.类.函数.标签名`，也不能用 `goto Other.cleanup;` 跳到其他函数。跨函数限定名写法会在编译期报错（LID 12280：使用goto跳转，标签[...]未在本函数中定义!!）。

## 1. 基本用法

- `label 名称;` 声明一个标签（不带动任何代码，单独成句）。
- `goto 名称;` 跳转到**当前函数内**该标签所在位置；标签可以写在 `goto` 之前（后向跳转）或之后（前向跳转）。
- `goto` 后面只接受一个标识符，不能写表达式、括号或带点的限定名。
- 标签名与变量名使用同一套标识符规则（字母 / 数字 / 下划线，不以数字开头，不能是关键字）。
- 同一函数内标签不能重名（LID 12281）；当前函数内找不到目标标签会报 LID 12280。

### 前向跳转：跳出多层嵌套

```s
class GotoDemo {
    static process() {
        int i = 0
        while i < 10 {
            int j = 0
            while j < 10 {
                if i * j > 20 {
                    goto done;
                }
                j++
            }
            i++
        }
    label done;
        global.println("done")
    }

    static fun() {
        process()
    }
}
```

`done` 与 `goto done;` 都在 `process()` 方法内，因此是合法跳转。

### 后向跳转：用 goto 组成循环

```s
class GotoDemo {
    static fun() {
        int i = 0
        label loopStart;
        i++
        if i < 5 {
            goto loopStart;
        }
        global.println("i=" + i.toString())
    }
}
```

### 错误示例：跨函数跳转（不要这样写）

```s
class GotoDemo {
    static fun() {
        # 错误：Other.cleanup 是另一个函数里的标签，不在当前函数中
        goto Other.cleanup;
    }
}

class Other {
    static cleanup() {
    label cleanup;
        global.println("cleanup")
    }
}
```

编译器会把 `Other` 当作标签名并在当前函数中查找，最终报 LID 12280：`使用goto跳转，标签[Other]未在本函数中定义!!`。

## 2. 标签作用域与约束

- **只在本函数内跳转**：标签的作用域是当前函数，不存在 `命名空间.类.函数.标签名` 这种跨函数限定写法。
- **只接受标签名**：`goto retry;` 合法；`goto(名称)`、`goto 表达式`、`goto Other.cleanup` 都不合法。
- **标签不可重名**：同一函数内重复定义同名标签会报 LID 12281。
- **不要跳进作用域内部**：目标标签应位于当前函数内可合法到达的位置，不能跳入局部变量仍未初始化的块中。
- 与 `for` / `while` / `switch` 自带的中断语句不同：`label`/`goto` 是更底层的定向跳转，适合「多层 `break` 做不到」的场景；普通循环优先用 `break` / `continue`，可读性更好。

## 3. 块形式标签（配合 catch / finally）

`label 名称 { ... }` 是带代码块的标签，主要用于 `label{}catch{}` 异常捕获；它不是供 `goto` “跳出去”的命名块。块形式标签里的 `goto` 同样只能指向当前函数内的标签。异常捕获的完整规则见 [try.md](./try.md)。

## 4. 完整示例

```s
class GotoDemo {
    static fun() {
        int i = 0
        label loopStart;
        i++
        if i < 3 {
            goto loopStart;
        }
        goto done;
        global.println("skipped")
    label done;
        global.println("done i=" + i.toString())
    }
}
```

运行结果：

```
done i=3
```

> 库参考：标准库 `System` 命名空间下的异常 / 资源相关类型（如 `Exception`）配合 `try / catch / finally` 使用，详见 `../lib/Core/` 对应文档。
