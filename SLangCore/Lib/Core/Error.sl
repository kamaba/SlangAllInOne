public class Error extends Object
{
    # ── Core fields ──

    # Numeric error code
    Int32 code = 0

    # Human-readable error description
    string message = ""

    # ── Constructors ──

    override _init_()
    {
        this.code = 0
        this.message = ""
    }

    _init_( Int32 code )
    {
        this.code = code
        this.message = ""
    }

    _init_( Int32 code, string msg )
    {
        this.code = code
        this.message = msg
    }

    # ── Property getters ──

    get Int32 getErrorCode()
    {
        ret this.code
    }

    get string getMessage()
    {
        ret this.message
    }

    # ── Methods ──

    override string toString()
    {
        string s = "Error"
        if (this.code != 0)
        {
            s = s + " (code=" + this.code.toString() + ")"
        }
        if (this.message.length() > 0)
        {
            s = s + ": " + this.message
        }
        ret s
    }
}

public enum CoreError extends Error
{
    None = { code = 1 }
}

public enum MathOpError extends Error
{
    Overflow = { code = 1 }
    Underflow = { code = 2 }
    DivisionByZero = { code = 3 }
    InvalidArgument = { code = 4 }
    InvalidOperation = { code = 4 }
}

# P5-3: pool-exhaustion singleton thrown by the C VM when the SBA small-block
# pool is used up (design SMALL_BLOCK_ALLOCATOR_DESIGN.md). The VM resolves
# this enum by name ("Core.MemoryError" / "MemoryError") and reads the OOM
# static slot, so label{}catch{} can recover from out-of-memory.
public enum MemoryError extends Error
{
    OOM = { code = 5, message = "small-block pool exhausted" }
}

# requires/ensures 契约子句违规错误（P6c 终态）：
# 前端把子句展开为包装器检查代码，违规时 throw ClauseError.Require / ClauseError.Ensure，
# 调用方 label{}catch{} 按类型捕获（与 Math 模块的 ContractError 互不相干，避免双模块撞名）。
public enum ClauseError extends Error
{
    Require = { code = 1, message = "requires clause violated" }
    Ensure = { code = 2, message = "ensures clause violated" }
}

