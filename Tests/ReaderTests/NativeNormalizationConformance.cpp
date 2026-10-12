#include "AndroidRegex.h"
#include <algorithm>
#include <array>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>
#include <unordered_set>
#include <stdexcept>
static std::vector<uint16_t> parse(const std::string &input) {
    std::vector<uint16_t> out;std::istringstream words(input);std::string token;
    while(words>>token) { unsigned n=std::stoul(token,nullptr,16);if(n>0x10ffff)throw std::runtime_error("bad scalar");
        if(n<0x10000)out.push_back(n);else{n-=0x10000;out.push_back(0xd800+(n>>10));out.push_back(0xdc00+(n&1023));}}
    return out;
}
static void verify(int form,const std::vector<uint16_t> &input,const std::vector<uint16_t> &expected) {
    auto size=yr_normalize(form,input.data(),input.size(),nullptr,0);
    if(size.kind||size.value!=expected.size())throw std::runtime_error("preflight differs");
    std::vector<uint16_t> output(expected.size()+1,0xbeef);
    auto result=yr_normalize(form,input.data(),input.size(),output.data(),expected.size());
    if(result.kind||result.value!=expected.size()||output.back()!=0xbeef||!std::equal(expected.begin(),expected.end(),output.begin()))throw std::runtime_error("native output differs");
}
int main(int argc,char **argv) {
 try {
    if(argc!=2)throw std::runtime_error("one official dataset is required");
    std::ifstream file(argv[1]);if(!file)throw std::runtime_error("dataset unavailable");
    std::string line;int rows=0,operations=0;bool part1=false;std::unordered_set<uint32_t> listed;
    while(std::getline(file,line)) {
        line=line.substr(0,line.find('#'));if(!line.empty()&&line[0]=='@')part1=line.find("@Part1")==0;if(line.empty()||line[0]=='@'||line.find(';')==std::string::npos)continue;
        std::array<std::vector<uint16_t>,5> columns;std::istringstream parts(line);std::string word;
        for(int i=0;i<5;i++){if(!std::getline(parts,word,';'))throw std::runtime_error("bad columns");columns[i]=parse(word);}
        if(part1){std::istringstream field(line.substr(0,line.find(';')));std::string hex;field>>hex;listed.insert(std::stoul(hex,nullptr,16));}
        for(int form=0;form<4;form++)for(int column=0;column<5;column++) {
            int expected=form==0?(column<3?1:3):form==1?(column<3?2:4):form==2?3:4;
            verify(form,columns[column],columns[expected]);operations++;
        }
        rows++;
    }
    if(rows<19000)throw std::runtime_error("dataset too small");
    int identities=0;
    for(uint32_t scalar=0;scalar<=0x10ffff;scalar++)if(!listed.count(scalar)) {
        std::vector<uint16_t> value;if(scalar<=0xffff)value.push_back(scalar);else{uint32_t n=scalar-0x10000;value.push_back(0xd800+(n>>10));value.push_back(0xdc00+(n&1023));}
        for(int form=0;form<4;form++){verify(form,value,value);identities++;}
    }
    uint16_t output=0xbeef,input=0;
    for(auto args:std::vector<std::array<int,3>>{{-1,1,1},{4,1,1},{0,-1,1},{0,1,-1}})
        if(yr_normalize(args[0],&input,args[1],&output,args[2]).kind!=2||output!=0xbeef)throw std::runtime_error("invalid parameters were accepted");
    if(yr_normalize(0,&input,4194305,&output,1).kind!=3||output!=0xbeef)throw std::runtime_error("input boundary read invalid memory");
    if(yr_normalize(0,&input,1,&output,4194305).kind!=3||output!=0xbeef)throw std::runtime_error("capacity boundary wrote invalid memory");
    if(yr_normalize(0,nullptr,1,&output,1).kind!=2||yr_normalize(0,&input,1,nullptr,1).kind!=2)throw std::runtime_error("null pointer accepted");
    for(int form=0;form<4;form++){verify(form,{},{});verify(form,{0xd800,0x78,0xdc00},{0xd800,0x78,0xdc00});verify(form,{0},{0});}
    uint16_t expanded=0xfdfa;auto preflight=yr_normalize(2,&expanded,1,nullptr,0);
    if(preflight.kind||preflight.value!=18)throw std::runtime_error("expansion length differs");
    std::vector<uint16_t> large(250000,expanded);
    if(yr_normalize(2,large.data(),large.size(),nullptr,0).kind!=3)throw std::runtime_error("oversized expansion accepted");
    std::cout<<"PASS fixed ICU 76.1 / Unicode 16 normalization rows="<<rows<<" operations="<<operations<<" unlisted identities="<<identities<<"; raw UTF-16, preflight, invalid pointers and allocation bounds"<<std::endl;
 }catch(const std::exception &e){std::cerr<<"FAIL "<<e.what()<<std::endl;return 1;}
}
