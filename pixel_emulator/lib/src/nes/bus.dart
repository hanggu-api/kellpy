/// Memória de 64 KB exposta à CPU.
abstract class Bus {
  int cpuRead(int addr);
  void cpuWrite(int addr, int value);
}