#!/bin/bash
# Setup script for HAI-DEF models
# This script creates directories and guides you to place the models

MODEL_BASE_DIR="../models"
mkdir -p "$MODEL_BASE_DIR"

echo "🏥 Clinico Model Integration Setup"
echo "======================================"
echo "Base Model Directory: $MODEL_BASE_DIR"
echo ""

# 1. MedGemma 1.5 Setup
echo "1️⃣  MedGemma 1.5 (4B)"
MEDGEMMA_DIR="$MODEL_BASE_DIR/medgemma-1.5-4b"
mkdir -p "$MEDGEMMA_DIR"

echo "   Checking status..."
if [ -z "$(ls -A $MEDGEMMA_DIR)" ]; then
    echo "   ❌ Model files missing."
    echo "   👉 ACTION REQUIRED:"
    echo "      1. Locate the MedGemma files you downloaded."
    echo "      2. Move them into this folder:" 
    echo "         $(cd "$MEDGEMMA_DIR" && pwd)"
    echo "      3. Ensure 'config.json' and '.safetensors' files are inside."
else
    echo "   ✅ MedGemma files detected!"
fi
echo ""

# 2. MedASR Setup (Speech-to-Text)
echo "2️⃣  MedASR (Medical Speech)"
MEDASR_DIR="$MODEL_BASE_DIR/medasr"
mkdir -p "$MEDASR_DIR"
echo "   Checking status..."
# For now we use Whisper fallback, but directory is ready
if [ -z "$(ls -A $MEDASR_DIR)" ]; then
    echo "   ⚠️ Model missing (will fallback to Whisper)."
    echo "   To install the full 13b model later:"
    echo "   git clone https://huggingface.co/google/medasr $MEDASR_DIR"
else
    echo "   ✅ MedASR files detected."
fi
echo ""

# 3. MedSigLIP (Vision)
echo "3️⃣  MedSigLIP (Vision Encoder)"
MEDSIGLIP_DIR="$MODEL_BASE_DIR/medsiglip"
mkdir -p "$MEDSIGLIP_DIR"
echo "   Checking status..."
if [ -z "$(ls -A $MEDSIGLIP_DIR)" ]; then
    echo "   ⚠️ Model missing (will fallback to basic CLIP)."
    echo "   To install:"
    echo "   huggingface-cli download google/medsiglip --local-dir $MEDSIGLIP_DIR"
else
    echo "   ✅ MedSigLIP detected."
fi
echo ""



echo ""
echo "======================================"
echo "Run this script again after moving files to verify!"
