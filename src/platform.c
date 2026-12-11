#include <mruby.h>
#include <mruby/string.h>

/* The platform string this build states, in the form a full interpreter gives RUBY_PLATFORM: "x86_64-linux-gnu" on a
   Linux runner, and whatever the host's own tools say on any other. mruby states none, so the value comes from the
   build, which is the only place a wrong one can be introduced.

   The build writes it to a header rather than passing it as a macro on the command line, because a value with dashes
   and dots in it has to survive quoting to arrive as a string literal, and a header has no quoting to survive. A build
   that writes no header defines no constant at all, and every reader of it in the library answers nil rather than a
   guess. */
#if defined(__has_include)
# if __has_include("mrb_system_platform.h")
#  include "mrb_system_platform.h"
# endif
#endif

void
mrb_mruby_system_gem_init(mrb_state *mrb)
{
#ifdef MRB_SYSTEM_PLATFORM
  mrb_define_const(mrb, mrb->object_class, "RUBY_PLATFORM",
                   mrb_str_new_cstr(mrb, MRB_SYSTEM_PLATFORM));
#endif
}

void
mrb_mruby_system_gem_final(mrb_state *mrb)
{
  (void)mrb;
}
