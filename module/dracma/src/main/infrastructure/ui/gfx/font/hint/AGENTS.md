# infrastructure/ui/gfx/font/hint

**Papel.** Interpretador do bytecode TrueType (`fpgm`, `prep`, programas de glifo): estado gráfico, aritmética de ponto fixo como o FreeType, instruções por família (`ops_*`) e carga de glifo hinted (`load.zig`).

**Restrições.** Só computação sobre bytes; cada instrução deve imitar o FreeType para os pixels baterem. Sem E/S.

**Encaixe na arquitetura.** Usado por `../outline`/`../font` para glifos nítidos em tamanhos pequenos.
