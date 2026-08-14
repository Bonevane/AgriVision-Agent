import os
import sys

# Ensure stdout supports UTF-8 for printing emojis on Windows
if sys.stdout and hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8')
import shutil
import uuid
from typing import Optional, TypedDict, Annotated
from dotenv import load_dotenv
from langgraph.graph.message import add_messages
from langchain_core.messages import AnyMessage, HumanMessage, AIMessage, ToolMessage
from langchain_core.prompts import ChatPromptTemplate
from langchain_classic.chains.combine_documents import create_stuff_documents_chain
from langchain_ollama import ChatOllama
from langgraph.prebuilt import ToolNode, tools_condition
from langgraph.graph import START, END, StateGraph
from tools.search_wheat_info import wheat_info_tool
from tools.weather import weather_info_tool
from tools.search_tool import search
from tools.rust_detection import rust_detection_tool
from tools.rust_segmentation import rust_segmentation_tool
from tools.search_rust_treatment import rust_treatment_tool
from core.wheat_prompt import SYSTEM
from langchain_core.runnables import RunnableLambda

# Load environment variables
load_dotenv()

# Create uploads directory if it doesn't exist
UPLOAD_FOLDER = "uploads"
if not os.path.exists(UPLOAD_FOLDER):
    os.makedirs(UPLOAD_FOLDER)

# Setup LLM with Google Gemini
# llm = ChatGoogleGenerativeAI(
#     model="gemini-2.5-flash",
#     temperature=0,
#     api_key=os.getenv("GEMINI_API_KEY")
# )

llm = ChatOllama(
    model="gemma4:e2b-it-qat",
    temperature=0.1
)

HISTORY_FILE = "history.txt"
if os.path.exists(HISTORY_FILE):
    with open(HISTORY_FILE, "w") as file:
        file.write("")

# History management functions

def copy_image_to_uploads(image_path):
    """Copy an image file to the uploads directory and return the new path."""
    if not os.path.exists(image_path):
        return None
    
    # Generate a unique filename
    file_extension = os.path.splitext(image_path)[1]
    new_filename = f"{uuid.uuid4()}{file_extension}"
    new_path = os.path.join(UPLOAD_FOLDER, new_filename)
    
    try:
        shutil.copy2(image_path, new_path)
        return new_path
    except Exception as e:
        print(f"Error copying image: {e}")
        return None

def read_previous_history():
    """Read the previous_response_id from the history file."""
    if os.path.exists(HISTORY_FILE):
        with open(HISTORY_FILE, "r", encoding="utf-8") as file:
            return file.read().strip()
    return None


def write_previous_history(messages):
    """Append the messages to the history file."""
    with open(HISTORY_FILE, "a", encoding="utf-8") as file:
        # Handle both string and list content
        if isinstance(messages, list):
            # If it's a list of content items, convert to a string representation
            message_str = str(messages)
        else:
            # If it's already a string, use it directly
            message_str = str(messages)

        file.write(message_str + "\n")


# Define the prompt template for the main agent interaction
agent_prompt = ChatPromptTemplate.from_messages(
    [
        ("system", SYSTEM.format(context="")),
        ("placeholder", "{messages}"),
    ]
)

# Document chain setup
document_chain_prompt = ChatPromptTemplate.from_messages(
    [
        ("system", SYSTEM),
        ("human", "{input}"),
    ]
)
question_answering_chain = create_stuff_documents_chain(
    llm, document_chain_prompt)

# Tools
tools = [
    wheat_info_tool, 
    rust_detection_tool,
    rust_segmentation_tool,
    rust_treatment_tool, 
    weather_info_tool,
    search
    ]

# Debug: Print tool information
print("🔧 Available tools:")
for tool in tools:
    print(f"   - {tool.name}: {tool.description[:100]}...")

# Bind tools to the LLM
print("🔗 Binding tools to Gemini...")
try:
    llm_with_tools = llm.bind_tools(tools)
    print("✅ Tools bound successfully!")
except Exception as e:
    print(f"❌ Error binding tools: {e}")
    print("🔄 Using LLM without tools as fallback")
    llm_with_tools = llm

agent_chain = agent_prompt | llm_with_tools

# Define the agent state


class AgentState(TypedDict):
    messages: Annotated[list[AnyMessage], add_messages]
    # You can add more state fields here if needed


def assistant(state: AgentState):
    print("🤖 Assistant processing messages...")
    print(f"📝 Input messages count: {len(state['messages'])}")
    
    response = agent_chain.invoke({"messages": state["messages"]})
    
    print(f"🔍 Response type: {type(response)}")
    print(f"📤 Response content: {response.content}")
    print(f"🛠️  Tool calls: {getattr(response, 'tool_calls', None)}")
    if hasattr(response, 'additional_kwargs'):
        print(f"➕ Additional kwargs: {response.additional_kwargs}")
    if hasattr(response, 'response_metadata'):
        print(f"📊 Response metadata: {response.response_metadata}")
    
    return {"messages": [response]}


# Build the graph
builder = StateGraph(AgentState)

def debug_assistant(state: AgentState):
    """Assistant node with debugging."""
    print("🤖 Assistant processing messages...")
    print(f"📝 Input messages count: {len(state['messages'])}")
    
    response = agent_chain.invoke({"messages": state["messages"]})
    
    print(f"🔍 Response type: {type(response)}")
    print(f"📤 Response content: {response.content}")
    print(f"🛠️  Tool calls: {getattr(response, 'tool_calls', None)}")
    if hasattr(response, 'additional_kwargs'):
        print(f"➕ Additional kwargs: {response.additional_kwargs}")
    if hasattr(response, 'response_metadata'):
        print(f"📊 Response metadata: {response.response_metadata}")
    
    return {"messages": [response]}

def debug_tools(state: AgentState):
    """Tool node with debugging."""
    print("🔧 Tools node activated!")
    last_message = state["messages"][-1]
    if hasattr(last_message, 'tool_calls') and last_message.tool_calls:
        print(f"🛠️  Tool calls to execute: {len(last_message.tool_calls)}")
        for i, tool_call in enumerate(last_message.tool_calls):
            print(f"   Tool {i+1}: {tool_call.get('name', 'Unknown')} with args: {tool_call.get('args', {})}")
    else:
        print("⚠️  No tool calls found in last message!")
    
    tool_node = ToolNode(tools)
    result = tool_node.invoke(state)
    
    print(f"🔨 Tool execution completed. Result messages: {len(result['messages'])}")
    return result

builder.add_node("assistant", debug_assistant)
builder.add_node("tools", debug_tools)
builder.add_edge(START, "assistant")

def debug_tools_condition(state: AgentState):
    """Debug wrapper for tools_condition."""
    last_message = state["messages"][-1]
    print(f"🤔 Checking if tools should be called...")
    print(f"📧 Last message type: {type(last_message)}")
    print(f"🛠️  Has tool_calls: {hasattr(last_message, 'tool_calls')}")
    if hasattr(last_message, 'tool_calls'):
        print(f"🔢 Tool calls count: {len(last_message.tool_calls) if last_message.tool_calls else 0}")
    
    condition_result = tools_condition(state)
    print(f"➡️  Condition result: {condition_result}")
    return condition_result

builder.add_conditional_edges(
    "assistant",
    debug_tools_condition,
    {
        "tools": "tools",
        END: END
    }
)
builder.add_edge("tools", "assistant")
wheat_rust_agent = builder.compile()


def get_final_response(messages):
    """Extract the final response from the list of messages."""
    print("🚀 Starting get_final_response...")
    
    previous_messages = read_previous_history()
    if previous_messages:
        messages = [HumanMessage(content=previous_messages)] + messages
    
    print(f"📨 Invoking agent with {len(messages)} messages...")
    response = wheat_rust_agent.invoke({"messages": messages})
    
    print(f"📋 Agent response contains {len(response['messages'])} messages")
    
    # Debug: Print all messages in response
    for i, msg in enumerate(response['messages']):
        print(f"   Message {i}: {type(msg)} - Content: {getattr(msg, 'content', '')[:100]}...")
        if hasattr(msg, 'tool_calls') and msg.tool_calls:
            print(f"      Tool calls: {len(msg.tool_calls)}")
    
    # Find the final AI message without tool calls
    final_response = None
    for m in reversed(response['messages']):
        if isinstance(m, AIMessage) and not getattr(m, 'tool_calls', None):
            final_response = m
            break
    
    if final_response:
        write_previous_history(final_response.content)
        print("✅ Wheat Rust Agent's Response:", final_response)
        return final_response.content
    else:
        print("⚠️  No final AI message found without tool calls!")
        # Return the last AI message regardless
        for m in reversed(response['messages']):
            if isinstance(m, AIMessage):
                write_previous_history(m.content)
                print("🔄 Wheat Rust Agent's Response (with tool calls):", m)
                return m.content
        
        print("❌ No AI message found in response!")
        return "Sorry, I couldn't process your request properly."


def chat_interface():
    """CLI-based chat interface for the Wheat Rust Agent."""
    print("🌾 Welcome to the Wheat Rust Agent! 🌾")
    print("I'm here to help you with wheat farming and rust disease management.")
    print("\n📋 How to use:")
    print("• Type your questions normally")
    print("• To upload an image, use: image:/path/to/your/image.jpg")
    print("• Supported formats: .jpg, .jpeg, .png, .bmp")
    print("• Type 'exit' or 'quit' to end the conversation.\n")
    
    while True:
        user_input = input("You: ").strip()
        
        if user_input.lower() in ['exit', 'quit']:
            print("Goodbye! Happy farming! 🌾")
            break
        
        if not user_input:
            print("Please enter a question or message.")
            continue
        
        # Check if user is providing an image path
        if user_input.startswith("image:"):
            image_path = user_input[6:].strip()
            
            # Handle different path formats
            if image_path.startswith('"') and image_path.endswith('"'):
                image_path = image_path[1:-1]  # Remove quotes
            
            if os.path.exists(image_path):
                # Check if it's a supported image format
                supported_formats = ['.jpg', '.jpeg', '.png', '.bmp', '.tiff', '.tif']
                file_ext = os.path.splitext(image_path)[1].lower()
                
                if file_ext not in supported_formats:
                    print(f"Error: Unsupported image format '{file_ext}'. Supported formats: {', '.join(supported_formats)}")
                    continue
                
                # Copy image to uploads folder
                copied_path = copy_image_to_uploads(image_path)
                if copied_path:
                    print(f"📸 Image uploaded successfully: {os.path.basename(copied_path)}")
                    human_message = HumanMessage(
                        content=f"I've provided an image at {copied_path}. Please analyze it for wheat rust diseases using the appropriate tools."
                    )
                else:
                    print("Error: Failed to copy image to uploads folder.")
                    continue
            else:
                print(f"Error: Image file not found at '{image_path}'")
                print("💡 Tip: Use the full path to your image file, e.g., image:C:\\path\\to\\your\\image.jpg")
                continue
        else:
            human_message = HumanMessage(content=user_input)
        
        try:
            response = get_final_response([human_message])
            print(f"\nWheat Rust Agent: {response}\n")
        except Exception as e:
            print(f"Error: {str(e)}")
            print("Please try again.\n")


if __name__ == "__main__":
    chat_interface()
