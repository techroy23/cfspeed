# Java (experimental CLI)
JDK 21, standard library only.
    javac -d /tmp/cfspeed-java cfspeed_java/Main.java
    java -cp /tmp/cfspeed-java Main --duration 5 --json
Direct HTTP(S) and explicit unauthenticated HTTP proxy configuration; SOCKS5, HTTPS proxy, TLS bypass, stable SDK and caller cancellation are not supported. Completed successful response bytes only. Proxy integration is not yet tested.
