#pragma once
#include <QStringView>
#include <sys/mman.h>
#include <cstring>

// Linux only. One private page range, no reallocations or Qt string holding
// the complete response. Build the wire frame in place, escaping JSON directly.
class SecretFrame final {
    static constexpr int capacity = 8192;
    static constexpr char prefix[] = R"({"type":"post_auth_message_response","response":")";
    static constexpr int begin = 4 + sizeof(prefix)-1;
    char *data = nullptr;
    int pos = begin;
public:
    SecretFrame() {
        void *p = mmap(nullptr,capacity,PROT_READ|PROT_WRITE,MAP_ANONYMOUS|MAP_PRIVATE,-1,0);
        if (p == MAP_FAILED) return;
        if (madvise(p,capacity,MADV_DONTDUMP) || madvise(p,capacity,MADV_WIPEONFORK)
            || mlock(p,capacity)) { munmap(p,capacity); return; }
        data = static_cast<char*>(p);
    }
    SecretFrame(const SecretFrame&) = delete;
    SecretFrame& operator=(const SecretFrame&) = delete;
    ~SecretFrame() { if (data) { clear(); munmap(data,capacity); } }
    bool ready() const { return data != nullptr; }
    bool empty() const { return pos == begin; }
    void clear() {
        if (data) explicit_bzero(data,capacity);
        pos = begin;
    }
    // Store UTF-16 code units as JSON escapes. Keep surrogate pairs together.
    bool append(QStringView text) {
        if (!data || !text.isValidUtf16() || text.size() > 1024-(pos-begin)/6) return false;
        static constexpr char digits[] = "0123456789abcdef";
        for (auto c : text) {
            unsigned u = c.unicode();
            if (u < 32 || u == 127) { clear(); return false; }
            data[pos++] = '\\'; data[pos++] = 'u';
            for (int shift=12; shift>=0; shift-=4) data[pos++] = digits[(u >> shift)&15];
        }
        return true;
    }
    void erase() {
        if (empty()) return;
        int n = (pos-begin >= 12 && data[pos-4]=='d' && data[pos-3]>='c' && data[pos-3]<='f') ? 12 : 6;
        pos -= n;
        explicit_bzero(data+pos,n);
    }
    template<class Writer> bool transmit(Writer writeFrame) {
        if (!data) return false;
        quint32 length = pos+2-4;
        std::memcpy(data,&length,4);
        std::memcpy(data+4,prefix,sizeof(prefix)-1);
        data[pos]='"'; data[pos+1]='}';
        bool ok = writeFrame(data,pos+2);
        clear();
        return ok;
    }
};
