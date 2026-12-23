package com.tideo.autobrightness.platform.privilege;

oneway interface IForegroundAppCallback {
    void onForegroundPackage(String packageName) = 1;
}
