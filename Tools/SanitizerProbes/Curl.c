#include <curl/curl.h>
int main(void) {
  curl_global_init(CURL_GLOBAL_DEFAULT);
  for (int i = 0; i < 10; i++) {
    CURL *handle = curl_easy_init();
    curl_easy_setopt(handle, CURLOPT_URL, "http://127.0.0.1:1/");
    curl_easy_perform(handle);
    curl_easy_cleanup(handle);
  }
  curl_global_cleanup();
}
