#include <riglogic/RigLogic.h>
#include "rltests/dna/SyntheticFullReader.h"
#include <filesystem>
#include <iostream>

int main(int argc, char** argv) {
    if (argc != 2 || std::filesystem::exists(argv[1])) return 2;
    dna::SyntheticFullReader rig;
    auto stream = rl4::makeScoped<rl4::FileStream>(
        argv[1], rl4::FileStream::AccessMode::Write, rl4::FileStream::OpenMode::Binary);
    auto writer = rl4::makeScoped<rl4::BinaryStreamWriter>(stream.get());
    writer->setFrom(&rig);
    writer->write();
    if (!rl4::Status::isOk()) {
        std::cerr << rl4::Status::get().message << '\n';
        return 1;
    }
    return 0;
}
