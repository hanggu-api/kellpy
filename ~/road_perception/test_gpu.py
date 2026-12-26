import torch
print("PyTorch:", torch.__version__)
print("CUDA disponível:", torch.cuda.is_available())
if torch.cuda.is_available():
    print("GPU:", torch.cuda.get_device_name(0))
    print("VRAM total:", round(torch.cuda.get_device_properties(0).total_memory / 1024**3, 2), "GB")
    x = torch.randn(1024, 1024, device="cuda")
    print("Teste CUDA:", (x @ x).shape)
else:
    print("Execucao em CPU. MX350 (sm_61) nao e suportado pelo torch instalado.")
