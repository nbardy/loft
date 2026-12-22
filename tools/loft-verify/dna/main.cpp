// Offline rig evaluation only. The Loft runner receives ordinary float4 tables.
#include <riglogic/RigLogic.h>

#include <cmath>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace fs = std::filesystem;
using Values = rl4::ConstArrayView<float>;

static std::string name(rl4::StringView view) {
    std::string result(view.c_str(), view.size());
    if (result.find_first_of("\r\n\t") != std::string::npos || result.find('\0') != std::string::npos)
        throw std::runtime_error("Invalid control or channel name in DNA");
    return result;
}

static std::vector<std::string> fields(std::string line) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.empty() || line.back() == ',' || line.find('"') != std::string::npos)
        throw std::runtime_error("Expected unquoted, nonempty CSV fields");
    std::istringstream row(line);
    std::vector<std::string> out;
    for (std::string field; std::getline(row, field, ',');) {
        if (field.empty()) throw std::runtime_error("Empty CSV field");
        out.push_back(field);
    }
    return out;
}

static void append(std::vector<float>& dst, Values src, size_t expected, size_t width = 4) {
    if (src.size() != expected) throw std::runtime_error("Unexpected SDK channel count");
    for (size_t i = 0; i < src.size(); ++i) {
        if (!std::isfinite(src[i])) throw std::runtime_error("Non-finite rig output");
        dst.push_back(src[i]);
        if (width == 3 && i % 3 == 2) dst.push_back(0);
    }
    while (dst.size() % 4) dst.push_back(0);
}

static void save(const fs::path& path, const char* data, size_t size) {
    std::ofstream file;
    file.exceptions(std::ios::badbit | std::ios::failbit);
    file.open(path, std::ios::binary);
    file.write(data, static_cast<std::streamsize>(size));
    file.close();
}

int main(int argc, char** argv) try {
    static_assert(sizeof(float) == 4);
    if (argc != 2 && argc != 4) throw std::runtime_error("Usage: loft-dna rig.dna [frames.csv new-directory]");
    const std::uint16_t one = 1;
    if (*reinterpret_cast<const unsigned char*>(&one) != 1)
        throw std::runtime_error("The table writer requires a little-endian host");
    auto stream = rl4::makeScoped<rl4::FileStream>(
        argv[1], rl4::FileStream::AccessMode::Read, rl4::FileStream::OpenMode::Binary);
    auto reader = rl4::makeScoped<rl4::BinaryStreamReader>(stream.get());
    reader->read();
    if (!rl4::Status::isOk()) throw std::runtime_error(rl4::Status::get().message);
    rl4::Configuration config;
    config.floatingPointType = rl4::FloatingPointType::Float;
    config.rotationType = rl4::RotationType::EulerAngles;
    auto rig = rl4::makeScoped<rl4::RigLogic>(reader.get(), config);
    if (!rig.get() || !rig->getLODCount()) throw std::runtime_error("No evaluable rig in DNA");
    auto newPose = [&rig] {
        auto pose = rl4::makeScoped<rl4::RigInstance>(rig.get());
        if (!pose.get()) throw std::runtime_error("Cannot allocate rig instance");
        pose->setLOD(0);
        return pose;
    };
    auto defaults = newPose();
    std::map<std::string, std::uint16_t> raw;
    for (std::uint16_t i = 0; i < defaults->getRawControlCount(); ++i) {
        auto key = name(reader->getRawControlName(i));
        if (!raw.emplace(key, i).second) throw std::runtime_error("Ambiguous DNA control " + key);
        if (argc == 2) std::cout << i << '\t' << key << '\t' << defaults->getRawControl(i) << '\n';
    }
    if (argc == 2) return 0;

    std::ifstream csv(argv[2]);
    std::string line;
    if (!std::getline(csv, line)) throw std::runtime_error("Missing CSV header");
    std::vector<std::uint16_t> inputs;
    std::set<std::string> seen;
    for (const auto& key : fields(line)) {
        if (!raw.count(key)) throw std::runtime_error("Unknown raw control " + key);
        if (!seen.insert(key).second) throw std::runtime_error("Duplicate raw control " + key);
        inputs.push_back(raw.at(key));
    }

    const size_t joints = reader->getJointCount();
    const size_t shapes = reader->getBlendShapeChannelCount();
    const size_t maps = reader->getAnimatedMapCount();
    const size_t neural = reader->getMLControlCount();
    const size_t shapeRow = 3 * joints;
    const size_t mapRow = shapeRow + (shapes + 3) / 4;
    const size_t mlRow = mapRow + (maps + 3) / 4;
    const size_t stride = mlRow + (neural + 3) / 4;
    if (!stride) throw std::runtime_error("Rig has no output channels");
    std::vector<float> neutral, pose;
    append(neutral, rig->getNeutralJointValues(), joints * 9, 3);
    size_t frames = 0;
    while (std::getline(csv, line)) {
        auto row = fields(line);
        if (row.size() != inputs.size()) throw std::runtime_error("Invalid column count at frame " + std::to_string(frames));
        // This SDK runs ML before PSD. Some ML inputs can therefore read the previous pose's
        // PSD slots on a reused instance. Bake each frame like a fresh seek (including default qw).
        auto instance = newPose();
        for (size_t i = 0; i < row.size(); ++i) {
            size_t consumed = 0;
            const float value = std::stof(row[i], &consumed);
            if (!std::isfinite(value) || consumed != row[i].size()) throw std::runtime_error("Invalid value " + row[i]);
            instance->setRawControl(inputs[i], value);
        }
        rig->calculate(instance.get());
        append(pose, instance->getJointOutputs(), joints * 9, 3);
        append(pose, instance->getBlendShapeOutputs(), shapes);
        append(pose, instance->getAnimatedMapOutputs(), maps);
        append(pose, instance->getMLControlValues(), neural);
        ++frames;
    }
    if (csv.bad() || !frames) throw std::runtime_error("Unable to read pose frames");
    const auto axes = reader->getCoordinateSystem();
    const auto sign = reader->getRotationSign();
    std::ostringstream info;
    info << "frames\t" << frames << "\nstride\t" << stride
         << "\nunits\t" << (reader->getTranslationUnit() == dna::TranslationUnit::cm ? "cm" : "m")
         << '\t' << (reader->getRotationUnit() == dna::RotationUnit::degrees ? "degrees" : "radians")
         << "\naxes\t" << int(axes.x) << '\t' << int(axes.y) << '\t' << int(axes.z)
         << "\nrotation\t" << int(reader->getRotationSequence()) << '\t' << int(sign.x)
         << '\t' << int(sign.y) << '\t' << int(sign.z)
         << "\nshapes\t" << shapeRow << "\nmaps\t" << mapRow << "\nneural\t" << mlRow << '\n';
    for (std::uint16_t j = 0; j < joints; ++j)
        info << "joint\t" << j << '\t' << name(reader->getJointName(j)) << '\t' << reader->getJointParentIndex(j) << '\n';
    for (std::uint16_t i = 0; i < shapes; ++i)
        info << "shape\t" << i << '\t' << name(reader->getBlendShapeChannelName(i)) << '\n';
    for (std::uint16_t i = 0; i < maps; ++i)
        info << "map\t" << i << '\t' << name(reader->getAnimatedMapName(i)) << '\n';
    for (std::uint16_t i = 0; i < neural; ++i)
        info << "ml\t" << i << '\t' << name(reader->getMLControlName(i)) << '\n';
    const auto manifest = info.str();
    const fs::path out(argv[3]);
    if (!fs::create_directory(out)) throw std::runtime_error("Expected a new output directory");
    save(out / "Neutral.bin", reinterpret_cast<const char*>(neutral.data()), neutral.size() * sizeof(float));
    save(out / "Pose.bin", reinterpret_cast<const char*>(pose.data()), pose.size() * sizeof(float));
    save(out / "layout.tsv", manifest.data(), manifest.size());
    std::cout << frames << " frames, " << stride << " float4 rows per frame\n";
    return 0;
} catch (const std::exception& e) {
    std::cerr << "loft-dna: " << e.what() << '\n';
    return 1;
}
