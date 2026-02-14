package com.example.wiztree_android;

import android.os.ParcelFileDescriptor;

interface IUserService {
    void destroy();
    void executeCommand(in String[] command, in String[] env, in String dir, in ParcelFileDescriptor stdout, in ParcelFileDescriptor stderr);
    void scanFiles(in String rootPath, int maxDepth, in ParcelFileDescriptor resultOut);
}
