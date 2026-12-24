MODULE Modules;
  IMPORT SYSTEM;

  TYPE
    Module* = POINTER TO ModDesc;
    Command* = PROCEDURE;
    ModuleName* = ARRAY 32 OF CHAR;

    ModDesc* = RECORD
      name*: ModuleName;
      next*: Module;
      key*, num*, size*, refcnt*: INTEGER;
      data*, code*, imp*, cmd*, ent*, ptr*, unused: INTEGER (*addresses*)
    END;

  VAR root*: Module;

BEGIN
  ASSERT(SYSTEM.SIZE(ModDesc) = 80);
  (*ORL writes the head of the linked module-descriptor list at byte 20.*)
  SYSTEM.GET(20, root)
END Modules.
