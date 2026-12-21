#include "NGBackboardRouteTable.h"
#include <atomic>
#include <cassert>
#include <cstdio>
#include <thread>
#include <vector>

int main() {
    NGBackboardRouteTable table;
    std::atomic<unsigned> fresh{0}, errors{0}, reads{0};
    std::vector<std::thread> threads;
    for (unsigned k=0;k<8;++k) threads.emplace_back([&,k] {
        // All eight share their low hash bits: exercise real open-address collisions.
        const uint32_t atom = 1 + k*16;
        for (unsigned i=0;i<5000;++i) {
            bool isNew = false;
            if (!table.insert(atom,bool(k&1),bool(k&2),&isNew)) ++errors;
            if (isNew) ++fresh;
        }
    });
    for (unsigned k=0;k<4;++k) threads.emplace_back([&,k] {
        for (unsigned i=0;i<250000;++i) {
            unsigned id=(i+k)%8;
            bool floating=false, dark=false;
            if (table.lookup(1+id*16,&floating,&dark)) {
                if (floating!=bool(id&1) || dark!=bool(id&2)) ++errors;
            }
            if (table.lookup(0) || table.lookup(4000000000u+i)) ++errors;
            ++reads;
        }
    });
    for (auto &t:threads) t.join();
    assert(fresh==8 && errors==0 && reads==1000000);
    for (unsigned k=0;k<8;++k) {
        bool f=false,d=false;
        assert(table.lookup(1+k*16,&f,&d));
        assert(f==bool(k&1) && d==bool(k&2));
    }
    NGBackboardRouteTable full;
    for (unsigned i=1;i<=16;++i) { bool n=false; assert(full.insert(i,false,false,&n) && n); }
    bool n=true; assert(!full.insert(17,false,false,&n) && !n);
    assert(!full.insert(0,false,false,&n));
    assert(full.insert(5,true,true,&n) && !n);
    bool f=false,d=false; assert(full.lookup(5,&f,&d) && f && d);
    std::printf("ATOMIC_ROUTES_OK concurrent_reads=%u publishes=40000 fresh=8 collisions/full/duplicates=PASS\n",reads.load());
}
