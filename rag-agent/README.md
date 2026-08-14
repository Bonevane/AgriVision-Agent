# Wheat Rust Agent 🌾

A specialized AI agent for wheat rust disease detection, identification, and management using LangChain and LangGraph with Ollama.

## Overview

The Wheat Rust Agent is designed to help farmers and agricultural professionals with:
- **Wheat variety information** and rust resistance profiles
- **Rust disease detection** from wheat plant images
- **Detailed rust segmentation** analysis for infection assessment
- **Treatment recommendations** for wheat rust diseases
- **Weather-based disease risk** assessment

## Supported Rust Diseases

1. **Wheat Leaf Rust** (Puccinia triticina) - Orange-brown pustules on leaves
2. **Wheat Stripe Rust** (Puccinia striiformis) - Yellow stripes on leaves
3. **Wheat Stem Rust** (Puccinia graminis) - Red-brown pustules on stems and leaf sheaths

## Features

### 🔍 Disease Detection
- Image-based rust disease identification
- Detailed segmentation analysis with severity assessment
- Pustule counting and distribution pattern analysis

### 📊 Treatment Guidance
- Fungicide application recommendations
- Cultural practice suggestions
- Integrated disease management strategies

### 🌱 Variety Information
- Wheat variety characteristics
- Rust resistance profiles
- Growing recommendations

### 🌤️ Weather Integration
- Weather-based disease risk assessment
- Environmental condition monitoring

## Installation

1. **Prerequisites**
   - Python 3.8+
   - Ollama installed and running
   - Required models: `llama3`, `nomic-embed-text`

2. **Install Dependencies**
   ```bash
   pip install -r requirements.txt
   ```

3. **Set up Ollama Models**
   ```bash
   ollama pull llama3
   ollama pull nomic-embed-text
   ```

## Usage

### CLI Interface

Run the wheat rust agent:
```bash
python app.py
```

### Example Interactions

1. **Ask about wheat varieties:**
   ```
   You: What are the best rust-resistant wheat varieties for winter planting?
   ```

2. **Image analysis:**
   ```
   You: image:/path/to/wheat_plant.jpg
   ```

3. **Treatment advice:**
   ```
   You: How should I treat wheat leaf rust in my field?
   ```

4. **Weather-based risk assessment:**
   ```
   You: What's the rust disease risk in Kansas today?
   ```

## Architecture

### Core Components

- **LangGraph Workflow**: Orchestrates the agent's decision-making process
- **Ollama LLM**: Local language model for reasoning and response generation
- **Vector Database**: ChromaDB for wheat variety and treatment information storage
- **Specialized Tools**: 
  - `wheat_info_tool`: Variety and resistance information
  - `rust_detection_tool`: Image-based disease detection
  - `rust_segmentation_tool`: Detailed infection analysis
  - `rust_treatment_tool`: Treatment recommendations
  - `weather_info_tool`: Weather data for risk assessment

### Agent Workflow

1. **Input Processing**: Analyze user query or image
2. **Tool Selection**: Choose appropriate tools based on query type
3. **Information Retrieval**: Execute selected tools
4. **Response Generation**: Synthesize information into actionable advice

## Project Structure

```
Wheat-Rust-Agent/
├── app.py                          # Main CLI application
├── core/
│   ├── wheat_prompt.py             # System prompt for wheat rust agent
│   └── retriever.py                # Vector database retrievers
├── tools/
│   ├── search_wheat_info.py        # Wheat variety information tool
│   ├── rust_detection.py           # Rust disease detection tool
│   ├── rust_segmentation.py        # Rust segmentation analysis tool
│   ├── search_rust_treatment.py    # Treatment recommendation tool
│   ├── weather.py                  # Weather information tool
│   └── search_tool.py              # Web search tool
├── database/
│   └── chroma_db/                  # Vector database storage
├── uploads/                        # Image upload directory
└── requirements.txt                # Python dependencies
```

## Configuration

### Environment Variables

Create a `.env` file:
```env
OPENAI_API_KEY=your_openai_key_here  # Optional fallback for embeddings
WEATHER_API_KEY=your_weather_api_key  # For weather tool
```

### Ollama Setup

Ensure Ollama is running:
```bash
ollama serve
```

## Data Sources

The agent uses structured data about:
- Wheat varieties and their characteristics
- Rust disease treatment guidelines
- Historical weather patterns and disease correlations
- Best practices for wheat farming

## Contributing

1. Fork the repository
2. Create a feature branch
3. Add your improvements
4. Submit a pull request

## License

This project is licensed under the MIT License.

## Support

For questions or issues, please open a GitHub issue or contact the development team.

---

**Happy farming!** 🌾 The Wheat Rust Agent is here to help you maintain healthy wheat crops.