# PHP (experimental)
PHP 8.1+ with ext-curl. No Composer dependencies.
    php cfspeed_php/cfspeed.php --duration 5 --json
Uses curl_multi concurrent transfers and monotonic timing. Can also require the source and instantiate SpeedClient. HTTP(S)/SOCKS proxy configuration is passed to curl; integration tests and caller cancellation pending. Only complete successful responses count.
