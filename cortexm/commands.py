#!/usr/bin/env python3
"""Generate Thumbulator's static command tables from a module's ORPC build."""
from pathlib import Path
import re
import sys


def generate(makefile):
    modules = re.search(r"^MODULES := (.*)$", makefile.read_text(), re.M)[1].split()
    code = ['#include "ModuleInfo.h"']
    commands = []
    entries = []
    for mod_index, module in enumerate(modules):
        code.append(f'#include "{module}.h"')
        header = Path(f"{module}.h").read_text()
        start = len(commands)
        pattern = rf"^void (O_{module}_([A-Za-z_][A-Za-z0-9_]*))\(void\);$"
        for symbol, command in re.findall(pattern, header, re.M):
            if command != "_init" and len(command) < 32:
                commands.append(f'    {{"{command}", {symbol}}},')
        if len(module) >= 32:
            raise ValueError(f"Module name exceeds ModuleInfo.ModuleName: {module}")
        next_module = f"&modules[{mod_index+1}]" if mod_index+1 < len(modules) else "NULL"
        entries.append(f'    {{&O_ModuleInfo_ModDesc_tag, "{module}", {next_module}, {start}, {len(commands)}}},')

    code.extend([
        'static O_ModuleInfo_ModDesc modules[] = {',
        *entries,
        '};',
        'static const struct { const char *name; O_ModuleInfo_Command proc; } commands[] = {',
        *commands,
        '    {NULL, NULL}',
        '};',
        'O_ModuleInfo_Module comstime_module_root(void) { return modules; }',
        'O_ModuleInfo_Command comstime_module_command(int32_t number, uint8_t *name) {',
        '    if (number < 0 || number >= (int32_t)(sizeof(commands)/sizeof(*commands))-1)',
        '        return NULL;',
        '    memcpy(name, commands[number].name, strlen(commands[number].name)+1);',
        '    return commands[number].proc;',
        '}',
    ])
    return "\n".join(code) + "\n"


if __name__ == "__main__":
    content = generate(Path(sys.argv[1]))
    output = Path("commands.c")
    if not output.exists() or output.read_text() != content:
        output.write_text(content)
