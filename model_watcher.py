import os
import time
import shutil
import subprocess
import glob

downloads_dir = os.path.expanduser("~/Downloads")
target_dir = r"d:\Projects\ecobot\EcoBot"

print(f"Watching {downloads_dir} for full GGUF model...")

while True:
    # Look for the Q4_K_M.gguf file
    gguf_files = glob.glob(os.path.join(downloads_dir, "*Q4_K_M.gguf"))
    for file in gguf_files:
        if not os.path.exists(file + ".crdownload"):
            time.sleep(5) # Wait for browser to release lock
            filename = os.path.basename(file)
            print(f"\nFound {filename}! Moving to EcoBot project folder...")
            dest_file = os.path.join(target_dir, filename)
            shutil.move(file, dest_file)
            
            # Look for Modelfile
            mf_path = os.path.join(downloads_dir, "Modelfile")
            if os.path.exists(mf_path) and not os.path.exists(mf_path + ".crdownload"):
                shutil.move(mf_path, os.path.join(target_dir, "Modelfile"))
                
                print("Building Ollama model (ecobot-classifier)...")
                subprocess.run(["ollama", "create", "ecobot-classifier", "-f", "Modelfile"], cwd=target_dir)
                print("All Done! EcoBot model is fully installed and ready.")
                exit(0)
    time.sleep(10)
