/**
    Niobium Device Interface
    
    Copyright:
        Copyright © 2025, Kitsunebi Games
        Copyright © 2025, Inochi2D Project
    
    License:    $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
    Authors:
        Luna Nielsen
*/
module niovk.common.rc;
import niobium;

/**
    Implements refcounting.
*/
mixin template RefCountedImpl() {
    import numem.core.hooks;
    private uint rc_;
    
    /**
        Retains a reference to a valid object.

        Notes:
            The object validity is determined by the refcount.
            Uninitialized refcounted classes will be invalid.
            As such, releasing an invalid object will not
            invoke the destructor of said object.
    */
    override typeof(this) retain() @trusted @nogc nothrow {
        if (nu_atomic_load_32(rc_) != 0)
            nu_atomic_add_32(rc_, 1);
        
        return this;
    }

    /**
        Releases a reference from a valid object.

        Notes:
            The object validity is determined by the refcount.
            Uninitialized refcounted classes will be invalid.
            As such, releasing an invalid object will not
            invoke the destructor of said object.

        Returns:
            The class instance release was called on, $(D null) if
            the class was freed.
    */
    override typeof(this) release() @trusted @nogc nothrow {
        if (nu_atomic_load_32(rc_) != 0) {
            nu_atomic_sub_32(rc_, 1);

            // Handle destruction.
            if (nu_atomic_load_32(rc_) == 0) {
                auto self = this;
                nogc_trydelete(self);
                return null;
            }
        }

        return this;
    }
}