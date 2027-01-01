int filmFind(const char *title);
const char *filmSet(const char *back, int pad);
int filmFrame(unsigned char *to, int *wide, int *high);
void filmKey(unsigned int c, int code, unsigned long mods);
void filmMouse(int x, int y, int click);
int filmTouched(void);
void filmArea(int *at);
void filmMark(int on);
void filmEnd(void);
