import fcntl
import os
import signal
import subprocess


def sync(src, dst):
    with open(src) as f:
        data = f.read()
    os.rename(src, dst)
    subprocess.run('ls -la', shell=True, text=True)
    os.kill(os.getpid(), signal.SIGKILL)
    return data
